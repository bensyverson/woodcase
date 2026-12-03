//
//  PenPageParsingTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Format 2.26 puts every top-level node in a page: the model, its wire form, and the
/// wrap of a file older than that.
struct PenPageParsingTests {
    private func rect(_ id: String) -> String {
        #"{"id": "\#(id)", "type": "rectangle", "width": 10, "height": 10}"#
    }

    private func page(_ id: String, _ children: [String], extra: String = "") -> String {
        #"{"type": "page", "id": "\#(id)", "name": "\#(id.uppercased())", "children": [\#(children.joined(separator: ","))]\#(extra)}"#
    }

    private func parse(
        _ children: [String], version: String = "2.26", diagnostics: PenDiagnosticCollector? = nil
    ) throws -> PenDocument {
        try PenParser.parse(
            #"{"version": "\#(version)", "children": [\#(children.joined(separator: ","))]}"#, diagnostics: diagnostics
        )
    }

    /// The root `children` of what Woodcase writes: the pages, as the file spells them.
    private func writtenPages(_ document: PenDocument) throws -> [[String: AnyCodable]] {
        let tree = try JSONDecoder().decode([String: AnyCodable].self, from: PenParser.encode(document))
        guard case let .array(children)? = tree["children"] else { return [] }
        return children.compactMap {
            if case let .dictionary(object) = $0 {
                object
            } else {
                nil
            }
        }
    }

    @Test("The model writes format 2.26")
    func modelVersion() {
        #expect(PenDocument.currentFormatVersion == "2.26")
    }

    @Test("A paged file reads as its pages, in order, with their names and nodes")
    func readsPages() throws {
        let document = try parse([page("pgOne", [rect("aaa")]), page("pgTwo", [rect("bbb"), rect("ccc")])])
        #expect(document.pages.map(\.id) == ["pgOne", "pgTwo"])
        #expect(document.pages.map(\.name) == ["PGONE", "PGTWO"])
        #expect(document.pages.map { $0.children.map(\.id) } == [["aaa"], ["bbb", "ccc"]])
        #expect(document.firstPageChildren.map(\.id) == ["aaa"])
        #expect(document.allPageChildren.map(\.id) == ["aaa", "bbb", "ccc"])
    }

    @Test("A paged file writes its pages back, keeping a page's unknown keys and metadata")
    func roundTripsPages() throws {
        let extra = #", "metadata": {"type": "x"}, "zzz": 2"#
        let document = try parse([page("pgOne", [rect("aaa")], extra: extra), #"{"type": "page", "id": "pgTwo"}"#])
        #expect(document.pages[0].extras["zzz"] == .int(2))
        #expect(document.pages[1].name == nil)
        let pages = try writtenPages(document)
        #expect(pages.count == 2)
        #expect(pages[0]["type"] == .string("page"))
        #expect(pages[0]["zzz"] == .int(2))
        #expect(pages[0]["metadata"] == .dictionary(["type": .string("x")]))
        #expect(pages[1]["name"] == nil)
        #expect(pages[1]["children"] == nil)
        #expect(try PenParser.parse(PenParser.encode(document)) == document)
    }

    @Test("The first page's accessor reads and replaces the first page's nodes only")
    func firstPageAccessor() throws {
        var document = try parse([page("pgOne", [rect("aaa")]), page("pgTwo", [rect("bbb")])])
        document.firstPageChildren.append(PenNode(id: "new", common: PenNodeCommon(), kind: .rectangle(.init())))
        #expect(document.pages[0].children.map(\.id) == ["aaa", "new"])
        #expect(document.pages[1].children.map(\.id) == ["bbb"])
        #expect(document.pages[0].name == "PGONE")
    }

    @Test("A document built from nodes holds one page, named as Pen names a migrated one")
    func builtFromNodes() {
        let document = PenDocument(children: [])
        #expect(document.pages.map(\.id) == ["page"])
        #expect(document.pages.map(\.name) == ["Page 1"])
    }

    @Test("A document given no page holds one all the same")
    func neverNoPages() {
        #expect(PenDocument(pages: []).pages.map(\.id) == ["page"])
    }

    @Test("An older file's nodes move into one page, as Pen's save puts them",
          arguments: ["2.9", "2.17", "2.21", "2.22", "2.25"])
    func wrapsOlderFiles(version: String) throws {
        let diagnostics = PenDiagnosticCollector()
        let document = try parse([rect("aaa"), rect("bbb")], version: version, diagnostics: diagnostics)
        #expect(document.version == "2.26")
        #expect(document.pages.map(\.id) == ["page"])
        #expect(document.pages.map(\.name) == ["Page 1"])
        #expect(document.firstPageChildren.map(\.id) == ["aaa", "bbb"])
        #expect(!diagnostics.diagnostics.contains { $0.message.contains("outside") })
    }

    @Test("The new page takes the first free id, counting every node however deep")
    func wrapAvoidsTakenIDs() throws {
        let frame = #"{"id": "f", "type": "frame", "children": [\#(rect("page3"))]}"#
        let document = try parse([rect("page"), rect("page2"), frame], version: "2.25")
        #expect(document.pages.map(\.id) == ["page4"])
    }

    @Test("An empty file of any version gets a page", arguments: ["2.25", "2.26"])
    func emptyGetsAPage(version: String) throws {
        let document = try parse([], version: version)
        #expect(document.pages.map(\.id) == ["page"])
        #expect(document.pages.map(\.name) == ["Page 1"])
        #expect(document.firstPageChildren.isEmpty)
    }

    // MARK: - Malformed 2.26 input

    @Test("Nodes beside pages move to the end of the first page, with a warning")
    func looseNodes() throws {
        let diagnostics = PenDiagnosticCollector()
        let document = try parse(
            [rect("loose"), page("pgA", [rect("aaa")]), rect("loos2"), page("pgB", [rect("bbb")])],
            diagnostics: diagnostics
        )
        #expect(document.pages.map { $0.children.map(\.id) } == [["aaa", "loose", "loos2"], ["bbb"]])
        #expect(diagnostics.contains(atLeast: .warning))
        #expect(diagnostics.diagnostics.contains { $0.message.contains("outside") })
    }

    @Test("A 2.26 file with nodes and no page gets one holding them")
    func onlyLooseNodes() throws {
        let diagnostics = PenDiagnosticCollector()
        let document = try parse([rect("loose")], diagnostics: diagnostics)
        #expect(document.pages.map(\.id) == ["page"])
        #expect(document.firstPageChildren.map(\.id) == ["loose"])
        #expect(diagnostics.diagnostics.contains { $0.message.contains("outside") })
    }

    @Test("A page nested in a page or a frame becomes a page of its own, losing nothing")
    func nestedPages() throws {
        let diagnostics = PenDiagnosticCollector()
        let frame = #"{"id": "fr", "type": "frame", "children": [\#(page("deep", [rect("bbb")]))]}"#
        let document = try parse(
            [page("pgA", [page("inner", [rect("aaa")]), frame]), page("pgB", [])], diagnostics: diagnostics
        )
        #expect(document.pages.map(\.id) == ["pgA", "pgB", "deep", "inner"])
        #expect(document.pages.map { $0.children.map(\.id) } == [["fr"], [], ["bbb"], ["aaa"]])
        #expect(document.pages[3].name == "INNER")
        #expect(diagnostics.contains(atLeast: .warning))
    }

    /// The order of Pen 0.3.22's save of the same file.
    @Test("Nested pages go after every written page, in the order Pen puts them")
    func nestedPageOrder() throws {
        let deep = page("a2", [rect("rb")])
        let frame = #"{"id": "fr", "type": "frame", "children": [\#(page("a3", [rect("rd")]))]}"#
        let document = try parse([
            page("a", [page("a1", [rect("ra"), deep, rect("rc")]), frame, page("a4", [rect("re")])]),
            page("b", [page("b1", [rect("rg")])]),
            page("c", [rect("rh")]),
        ])
        #expect(document.pages.map(\.id) == ["a", "b", "c", "a4", "a3", "a1", "b1", "a2"])
    }

    @Test("A later node repeating an id is renamed, the same way every read, with a warning")
    func duplicateNodeIDs() throws {
        let diagnostics = PenDiagnosticCollector()
        let children = [page("pgA", [rect("x1"), rect("x1")]), page("pgB", [rect("x1"), rect("x1-2")])]
        let document = try parse(children, diagnostics: diagnostics)
        #expect(document.pages[0].children.map(\.id) == ["x1", "x1-3"])
        #expect(document.pages[1].children.map(\.id) == ["x1-4", "x1-2"])
        #expect(try parse(children) == document)
        #expect(diagnostics.diagnostics.count(where: { $0.severity == .warning && $0.message.contains("x1") }) == 2)
    }

    @Test("A ref keeps drawing what it drew: of two nodes sharing an id the reusable one keeps it")
    func duplicateKeepsTheComponent() throws {
        let component = #"{"id": "comp", "type": "frame", "reusable": true, "width": 20, "height": 20}"#
        let ref = #"{"id": "inst", "type": "ref", "ref": "comp"}"#
        let document = try parse([page("pgA", [rect("comp"), ref, component])])
        #expect(document.firstPageChildren.map(\.id) == ["comp-2", "inst", "comp"])
        #expect(document.firstPageChildren[2].common.reusable == true)
    }

    @Test("A node and a page sharing an id leave it to the node; repeated page ids are told apart")
    func duplicatePageIDs() throws {
        let document = try parse([page("pgA", [rect("pgB")]), page("pgB", []), page("pgB", [])])
        #expect(document.firstPageChildren.map(\.id) == ["pgB"])
        #expect(document.pages.map(\.id) == ["pgA", "pgB-2", "pgB-3"])
    }

    @Test("A newer minor is read as written: nothing is renamed in a file that will not be written")
    func newerMinorIsNotRepaired() throws {
        let document = try parse([page("pgA", [rect("x1"), rect("x1")])], version: "2.27")
        #expect(document.firstPageChildren.map(\.id) == ["x1", "x1"])
    }

    @Test("A document of more than one page says that reads see only the first")
    func multiPageNotice() throws {
        let diagnostics = PenDiagnosticCollector()
        _ = try parse([page("pgA", [rect("a")]), page("pgB", [rect("b")])], diagnostics: diagnostics)
        let notice = diagnostics.diagnostics.first { $0.message.contains("2 pages") }
        #expect(notice?.severity == .notice)
        #expect(notice?.message.contains("PGA") == true)
        #expect(notice?.message.contains("read-only") == true)

        let one = PenDiagnosticCollector()
        _ = try parse([page("pgA", [rect("a")])], diagnostics: one)
        #expect(one.diagnostics.isEmpty)
    }

    // MARK: - Whole-document passes

    @Test("A ref resolves a component on another page")
    func expandsAcrossPages() throws {
        let component = #"{"id": "comp", "type": "frame", "reusable": true, "width": 20, "height": 20}"#
        let ref = #"{"id": "inst", "type": "ref", "ref": "comp"}"#
        let document = try parse([page("pgA", [ref]), page("pgB", [component])])
        let expanded = PenRefExpander.expand(document)
        #expect(expanded.firstPageChildren.first?.kind.nodeType == .frame)
        #expect(expanded.pages.count == 2)
        let editable = EditableDocument(from: document)
        #expect(editable.expanded(for: .canvas).firstPageChildren.first?.kind.nodeType == .frame)
    }

    @Test("A library's components import from any of its pages")
    func importsFromAnyPage() throws {
        let component = #"{"id": "comp", "type": "frame", "reusable": true, "width": 20, "height": 20}"#
        let library = try parse([page("pgA", []), page("pgB", [component])])
        let definitions = PenImportResolver.definitions(for: ["L": "lib.pen"], libraries: ["lib.pen": library])
        #expect(definitions.components.keys.sorted() == ["L:comp"])
    }
}
