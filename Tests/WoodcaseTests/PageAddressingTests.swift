//
//  PageAddressingTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Node addresses in a document of several pages: no page means the first, ids resolve
/// document-wide, and a path printed for a later page names its page.
@MainActor
struct PageAddressingTests {
    private let document: EditableDocument

    init() throws {
        document = try PageAddressFixture.document()
    }

    private func candidates(_ address: String, in document: EditableDocument) -> [NodeAddressCandidate] {
        do {
            _ = try document.resolve(address)
            Issue.record("\(address) resolved")
            return []
        } catch let error as EditingError {
            return error.candidates
        } catch {
            Issue.record("\(error)")
            return []
        }
    }

    @Test("A path naming no page means the first page")
    func pathWithoutPage() throws {
        #expect(try document.resolve("Card/Title") == .node(id: "ttl01"))
        #expect(try document.resolve("Card") == .node(id: "crd01"))
        #expect(try document.resolve("Title") == .node(id: "ttl01"))
    }

    @Test("Ids resolve document-wide, plain, forced and as a path's first segment")
    func ids() throws {
        #expect(try document.resolve("lbl01") == .node(id: "lbl01"))
        #expect(try document.resolve("#lbl01") == .node(id: "lbl01"))
        #expect(try document.resolve("btn01/Label") == .node(id: "lbl01"))
        #expect(try document.resolve("chp01/lbl01") == .instanceDescendant(refID: "chp01", descendantKey: "lbl01"))
    }

    @Test("A page, by name or id, scopes the path that follows it")
    func pageQualified() throws {
        #expect(try document.resolve("Parts/Hero") == .node(id: "hro01"))
        #expect(try document.resolve("pgTwo/Hero") == .node(id: "hro01"))
        #expect(try document.resolve("#pgTwo/Card") == .node(id: "crd02"))
        #expect(try document.resolve("Parts/Button/Label") == .node(id: "lbl01"))
        #expect(try document.resolve("Parts/Label") == .node(id: "lbl01"))
        #expect(try document.resolve("Home/Card/Title") == .node(id: "ttl01"))
        #expect(try document.resolve("Parts/Chip/Label") == .instanceDescendant(refID: "chp01", descendantKey: "lbl01"))
        #expect(throws: EditingError.self) { try document.resolve("Home/Hero") }
    }

    @Test("A name found only on a later page fails, suggesting Page/Name")
    func laterPageName() throws {
        let found = candidates("Hero", in: document)
        #expect(found == [NodeAddressCandidate(id: "hro01", path: "Parts/Hero")])
        #expect(candidates("Button/Label", in: document) == [NodeAddressCandidate(id: "lbl01", path: "Parts/Button/Label")])
        for candidate in found {
            #expect(try document.resolve(candidate.path) == .node(id: candidate.id))
        }
    }

    @Test("A first segment that is both a page and a first-page node is ambiguous")
    func pageAndNode() throws {
        let clash = try PageAddressFixture.document(pages: #"""
        {"type":"page","id":"pgOne","name":"Home","children":[
         {"type":"frame","id":"prt01","name":"Parts","width":10,"height":10,"layout":"none","children":[
          {"type":"rectangle","id":"r0001","name":"Dot","width":1,"height":1}]}]},
        {"type":"page","id":"pgTwo","name":"Parts","children":[
         {"type":"rectangle","id":"r0002","name":"Dot","width":1,"height":1}]}
        """#)
        for address in ["Parts", "Parts/Dot"] {
            #expect(throws: EditingError.self) { try clash.resolve(address) }
        }
        let found = candidates("Parts/Dot", in: clash)
        #expect(found.count == 2)
        #expect(try Set(found.map { try clash.resolve($0.id) }) == [.node(id: "r0001"), .node(id: "r0002")])
        // Each side prints a path that pastes back.
        for id in ["prt01", "r0001", "r0002"] {
            #expect(try clash.resolve(clash.namePath(of: id)) == .node(id: id))
            #expect(try clash.resolve(clash.address(of: .node(id: id))) == .node(id: id))
        }
        #expect(clash.namePath(of: "r0001") == "#prt01/Dot")
        #expect(clash.namePath(of: "r0002") == "#pgTwo/Dot")
    }

    @Test("A bare page name or id is a page, not a node")
    func bareName() throws {
        for address in ["Parts", "pgTwo", "#pgTwo", "Home"] {
            let error = #expect(throws: EditingError.self) { try document.resolve(address) }
            guard case let .pageNotNode(written, pageID) = error else {
                Issue.record("\(address): \(String(describing: error))")
                continue
            }
            #expect(written == address)
            #expect(pageID == (address == "Home" ? "pgOne" : "pgTwo"))
        }
    }

    @Test("Two pages sharing a name resolve what only one of them holds, and print by id")
    func duplicatePageNames() throws {
        let twins = try PageAddressFixture.document(pages: #"""
        {"type":"page","id":"pgOne","name":"Home","children":[]},
        {"type":"page","id":"pgTwo","name":"Parts","children":[
         {"type":"rectangle","id":"r0001","name":"Dot","width":1,"height":1},
         {"type":"rectangle","id":"r0003","name":"Only","width":1,"height":1}]},
        {"type":"page","id":"pgThr","name":"Parts","children":[
         {"type":"rectangle","id":"r0002","name":"Dot","width":1,"height":1}]}
        """#)
        #expect(try twins.resolve("Parts/Only") == .node(id: "r0003"))
        #expect(candidates("Parts/Dot", in: twins).count == 2)
        #expect(twins.namePath(of: "r0002") == "#pgThr/Dot")
        #expect(try twins.resolve(twins.namePath(of: "r0002")) == .node(id: "r0002"))
    }

    @Test("A later page's node prints with its page; a first page's node prints as today")
    func namePaths() {
        #expect(document.namePath(of: "ttl01") == "Card/Title")
        #expect(document.namePath(of: "lbl01") == "Parts/Button/Label")
        #expect(document.namePath(ofDescendant: "lbl01", in: "chp01") == "Parts/Chip/Label")
        #expect(document.address(of: .node(id: "crd02")) == "Parts/Card")
    }

    @Test("Every printed address of every node resolves back")
    func roundTrip() throws {
        for id in document.allNodeIDs {
            #expect(try document.resolve(document.namePath(of: id)) == .node(id: id), "\(id)")
            #expect(try document.resolve(document.address(of: .node(id: id))) == .node(id: id), "\(id)")
        }
        let descendant = ResolvedNodeAddress.instanceDescendant(refID: "chp01", descendantKey: "lbl01")
        #expect(try document.resolve(document.address(of: descendant)) == descendant)
    }

    @Test("A page name that cannot be a segment prints as its id")
    func unusablePageName() throws {
        let odd = try PageAddressFixture.document(pages: #"""
        {"type":"page","id":"pgOne","name":"Home","children":[]},
        {"type":"page","id":"pgTwo","name":"a/b","children":[
         {"type":"rectangle","id":"r0001","name":"Dot","width":1,"height":1}]}
        """#)
        #expect(odd.namePath(of: "r0001") == "#pgTwo/Dot")
        #expect(try odd.resolve("#pgTwo/Dot") == .node(id: "r0001"))
    }

    @Test("On one page, paths and addresses are as before")
    func singlePage() throws {
        let one = try PageAddressFixture.singlePage()
        #expect(one.namePath(of: "ttl01") == "Card/Title")
        #expect(one.address(of: .node(id: "ttl01")) == "Card/Title")
        #expect(try one.resolve("Card/Title") == .node(id: "ttl01"))
        // A node sharing the page's name is not ambiguous on one page.
        let named = try PageAddressFixture.document(pages: #"""
        {"type":"page","id":"page","name":"Card","children":[
         {"type":"rectangle","id":"r0001","name":"Card","width":1,"height":1}]}
        """#)
        #expect(try named.resolve("Card") == .node(id: "r0001"))
        #expect(named.namePath(of: "r0001") == "Card")
    }

    @Test("A page argument takes a name, an id or a forced id")
    func pageArgument() throws {
        #expect(try document.resolvePage("Parts") == "pgTwo")
        #expect(try document.resolvePage("pgTwo") == "pgTwo")
        #expect(try document.resolvePage("#pgOne") == "pgOne")
        let missing = #expect(throws: EditingError.self) { try document.resolvePage("Nope") }
        #expect(missing?.candidates.map(\.id) == ["pgOne", "pgTwo"])
        let twins = try PageAddressFixture.document(pages: #"""
        {"type":"page","id":"pgOne","name":"A","children":[]},
        {"type":"page","id":"pgTwo","name":"A","children":[]}
        """#)
        let ambiguous = #expect(throws: EditingError.self) { try twins.resolvePage("A") }
        #expect(ambiguous?.candidates.map(\.id) == ["pgOne", "pgTwo"])
    }

    @Test("get --expand reads a node on a later page")
    func expandedLookup() throws {
        let found = try NodeLookup.find("Parts/Hero", in: document, expanding: true)
        #expect(found.node.id == "hro01")
        let inside = try NodeLookup.find("Parts/Chip/Label", in: document, expanding: false)
        #expect(inside.path == "Parts/Chip/Label")
    }
}
