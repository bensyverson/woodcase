//
//  PageReadTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Whole-document reads of several pages: `tree`, `find`'s rows and `lint`.
@MainActor
struct PageReadTests {
    private let document: EditableDocument

    init() throws {
        document = try PageAddressFixture.document()
    }

    @Test("A whole-document tree lists every page's nodes, each row naming its page")
    func everyPage() throws {
        let rows = try TreeView.rows(of: document)
        #expect(rows.map(\.id) == ["crd01", "ttl01", "btn01", "lbl01", "crd02", "hro01", "chp01"])
        #expect(rows.map(\.page) == ["pgOne", "pgOne", "pgTwo", "pgTwo", "pgTwo", "pgTwo", "pgTwo"])
        #expect(rows.first { $0.id == "lbl01" }?.address == "Parts/Button/Label")
    }

    @Test("One page's tree, and a subtree's rows, name the page too")
    func onePage() throws {
        #expect(try TreeView.rows(of: document, page: "pgTwo").map(\.id) == ["btn01", "lbl01", "crd02", "hro01", "chp01"])
        #expect(try TreeView.rows(of: document, root: "Parts/Button").map(\.page) == ["pgTwo", "pgTwo"])
        #expect(throws: EditingError.self) { try TreeView.rows(of: document, page: "nope") }
    }

    @Test("On one page, rows carry no page, in text or JSON, as before")
    func singlePage() throws {
        let one = try PageAddressFixture.singlePage()
        let rows = try TreeView.rows(of: one)
        #expect(rows.allSatisfy { $0.page == nil })
        let pages = TreeView.pageHeadings(of: one)
        #expect(pages.isEmpty)
        let json = try TreeFormatter.json(rows, documentRevision: "r", pages: pages)
        #expect(!json.contains("\"page"))
        #expect(TreeFormatter.text(rows, pages: pages) == TreeFormatter.text(rows))
    }

    @Test("The outline heads each page's rows, empty pages included")
    func headings() throws {
        let three = try PageAddressFixture.document(pages: #"""
        {"type":"page","id":"pgOne","name":"Home","children":[
         {"type":"rectangle","id":"r0001","name":"Dot","width":1,"height":1}]},
        {"type":"page","id":"pgTwo","name":"Empty","children":[]},
        {"type":"page","id":"pgThr","children":[
         {"type":"rectangle","id":"r0002","name":"Other","width":1,"height":1}]}
        """#)
        let lines = try TreeFormatter.text(TreeView.rows(of: three), pages: TreeView.pageHeadings(of: three))
            .split(separator: "\n").map { $0.split(separator: " ", omittingEmptySubsequences: true).map(String.init) }
        #expect(lines.map(\.first) == ["name", "Home", "Dot", "Empty", "#pgThr", "Other"])
        #expect(lines.map(\.last) == ["id", "pgOne", "r0001", "pgTwo", "pgThr", "r0002"])
        #expect(lines[1][1] == "page")
        let scoped = TreeView.pageHeadings(of: three, page: "pgTwo")
        #expect(scoped.map(\.id) == ["pgTwo"])
        #expect(TreeView.pageHeadings(of: three, root: "r0001").isEmpty)
    }

    @Test("A selection heads only the pages it has rows from")
    func selectionHeadings() throws {
        let rows = try TreeView.rows(of: document).filter { $0.id == "hro01" }
        let text = TreeFormatter.text(rows, listing: .selection, pages: TreeView.pageHeadings(of: document))
        #expect(text.contains("Parts"))
        #expect(!text.contains("Home"))
    }

    @Test("A whole-document lint covers every page; --page lints one")
    func lint() throws {
        let faulty = try PageAddressFixture.document(pages: #"""
        {"type":"page","id":"pgOne","name":"Home","children":[
         {"type":"text","id":"t0001","name":"A","content":"x"}]},
        {"type":"page","id":"pgTwo","name":"Parts","metadata":{"type":"x"},"children":[
         {"type":"text","id":"t0002","name":"A","content":"y"}]}
        """#)
        let all = try DocumentLinter.findings(in: faulty)
        #expect(Set(all.filter { $0.check == .textWithoutFill }.compactMap(\.nodeID)) == ["t0001", "t0002"])
        #expect(all.contains { $0.check == .pageKeyStripped })
        // Roots of one name on different pages are addressed apart, so they are no duplicates.
        #expect(!all.contains { $0.check == .duplicateName })
        let one = try DocumentLinter.findings(in: faulty, page: "pgOne")
        #expect(one.compactMap(\.nodeID) == ["t0001"])
        #expect(!one.contains { $0.check == .pageKeyStripped })
        #expect(try DocumentLinter.findings(in: faulty, page: "pgTwo").contains { $0.check == .pageKeyStripped })
    }

    @Test("A page with no usable name is linted: Pen renames it on save")
    func blankPageName() throws {
        let blank = try PageAddressFixture.document(pages: #"""
        {"type":"page","id":"pgOne","name":"Home","children":[]},
        {"type":"page","id":"pgTwo","name":"  ","children":[]}
        """#)
        let found = try DocumentLinter.findings(in: blank).filter { $0.check == .pageNameBlank }
        #expect(found.count == 1)
        #expect(found.first?.message.contains("pgTwo") == true)
    }
}
