//
//  PageAddressReviewTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Regressions from the review of page-aware addressing: a one-page document keeps its
/// paths whatever its page's id, connectors go where both their ends go, and a page
/// filter holds for a root inside an instance.
@MainActor
struct PageAddressReviewTests {
    private func run(_ line: String, in document: EditableDocument) throws -> BatchLineResult {
        let operation = try JSONDecoder().decode(BatchOperation.self, from: Data(line.utf8))
        return try BatchApplier.applyOne(operation, to: document)
    }

    // MARK: - One page whose id a node's name repeats

    /// One page with the default id `page`, and an instance and a nested frame named so.
    private static func shadowing() throws -> EditableDocument {
        try PageAddressFixture.document(pages: #"""
        {"type":"page","id":"page","name":"Page 1","children":[
         {"type":"frame","id":"cmp01","name":"Cmp","reusable":true,"x":0,"y":0,"width":9,"height":9,"layout":"none","children":[
          {"type":"text","id":"lbl01","name":"Label","content":"c"}]},
         {"type":"ref","id":"ins01","name":"page","ref":"cmp01","x":50,"y":0}]}
        """#)
    }

    @Test("On one page, a node named like the page's id keeps its paths")
    func singlePageNodeNamedLikeThePage() throws {
        let document = try Self.shadowing()
        let inside = ResolvedNodeAddress.instanceDescendant(refID: "ins01", descendantKey: "lbl01")
        #expect(try document.resolve("page") == .node(id: "ins01"))
        #expect(try document.resolve("page/Label") == inside)
        #expect(try document.resolve(document.namePath(ofDescendant: "lbl01", in: "ins01")) == inside)
        #expect(document.address(of: .node(id: "ins01")) == "page")
    }

    @Test("On one page, a frame named like the page's id is still the parent an add names")
    func singlePageAddIntoNodeNamedLikeThePage() throws {
        let document = try PageAddressFixture.document(pages: #"""
        {"type":"page","id":"page","name":"Page 1","children":[
         {"type":"frame","id":"frm01","name":"page","x":0,"y":0,"width":100,"height":100}]}
        """#)
        _ = try run(#"{"op":"add","parent":"page","node":{"type":"frame","id":"new01","name":"New"}}"#, in: document)
        #expect(document.parentID(of: "new01") == "frm01")
    }

    // MARK: - Connectors across a move

    private static let joined = #"""
    {"type":"page","id":"pgOne","name":"Home","children":[
     {"type":"frame","id":"one01","name":"One","x":0,"y":0,"width":100,"height":100},
     {"type":"frame","id":"two01","name":"Two","x":500,"y":0,"width":100,"height":100},
     {"type":"connection","id":"con01","source":{"path":"one01","anchor":"right"},"target":{"path":"two01","anchor":"left"}}]},
    {"type":"page","id":"pgTwo","name":"Parts","children":[]}
    """#

    @Test("A connector follows once the second of its ends arrives on the page")
    func connectorFollowsItsLastEnd() throws {
        let document = try PageAddressFixture.document(pages: Self.joined)
        let first = try run(#"{"op":"mv","target":"One","parent":"Parts"}"#, in: document)
        #expect(first.divergences.contains { $0.kind == .splitConnectors })
        let second = try run(#"{"op":"mv","target":"two01","parent":"Parts"}"#, in: document)
        #expect(document.pageID(containing: "con01") == "pgTwo")
        #expect(!second.divergences.contains { $0.kind == .splitConnectors })
    }

    @Test("Moving a component leaves alone a connector between instances that draw it")
    func componentMoveSplitsNothing() throws {
        let document = try PageAddressFixture.document(pages: #"""
        {"type":"page","id":"pgOne","name":"Home","children":[
         {"type":"frame","id":"cmp01","name":"Cmp","reusable":true,"x":0,"y":0,"width":9,"height":9,"layout":"none","children":[
          {"type":"frame","id":"dot01","name":"Dot","width":1,"height":1}]},
         {"type":"ref","id":"ins01","name":"A","ref":"cmp01","x":50,"y":0},
         {"type":"ref","id":"ins02","name":"B","ref":"cmp01","x":150,"y":0},
         {"type":"connection","id":"con01","source":{"path":"ins01/dot01","anchor":"right"},"target":{"path":"ins02/dot01","anchor":"left"}}]},
        {"type":"page","id":"pgTwo","name":"Parts","children":[]}
        """#)
        let result = try run(#"{"op":"mv","target":"Cmp","parent":"Parts"}"#, in: document)
        #expect(document.pageID(containing: "con01") == "pgOne")
        #expect(!result.divergences.contains { $0.kind == .splitConnectors })
    }

    // MARK: - The page filter

    @Test("A page filter refuses a root inside an instance on another page")
    func pageFilterOnInstanceRoot() throws {
        let document = try PageAddressFixture.document()
        #expect(throws: EditingError.self) {
            try TreeView.rows(of: document, root: "Parts/Chip/Label", page: "pgOne")
        }
        #expect(throws: EditingError.self) {
            try DocumentLinter.findings(in: document, root: "Parts/Chip/Label", page: "pgOne")
        }
        #expect(try TreeView.rows(of: document, root: "Parts/Chip/Label", page: "pgTwo").count == 1)
    }
}
