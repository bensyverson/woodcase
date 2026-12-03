//
//  PastePageTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Copy and paste in a document of several pages: what is copied off a later page is read
/// there, and copies, their definitions and their connectors land on one page.
@MainActor
struct PastePageTests {
    private static let pages = #"""
    {"type":"page","id":"pgOne","name":"Home","children":[
     {"type":"frame","id":"brd01","name":"Board","x":0,"y":0,"width":200,"height":200,"layout":"none","children":[
      {"type":"rectangle","id":"r0001","name":"Chip","x":10,"y":10,"width":20,"height":20}]}]},
    {"type":"page","id":"pgTwo","name":"Parts","children":[
     {"type":"frame","id":"far01","name":"Far","x":1000,"y":500,"width":300,"height":200,"layout":"none","children":[
      {"type":"rectangle","id":"r0002","name":"A","x":50,"y":50,"width":10,"height":10},
      {"type":"rectangle","id":"r0003","name":"B","x":100,"y":100,"width":10,"height":10}]},
     {"type":"frame","id":"end01","name":"End","x":2000,"y":500,"width":100,"height":100},
     {"type":"connection","id":"con01","source":{"path":"r0002","anchor":"right"},"target":{"path":"r0003","anchor":"left"}}]}
    """#

    private let document: EditableDocument

    init() throws {
        document = try PageAddressFixture.document(pages: Self.pages)
    }

    /// A clip of an instance, carrying the component it draws, out of another document.
    private func instanceClip() throws -> PenClip {
        let source = try PageAddressFixture.document(pages: #"""
        {"type":"page","id":"page","name":"Page 1","children":[
         {"type":"frame","id":"cmpAA","name":"Badge","reusable":true,"x":0,"y":0,"width":40,"height":20},
         {"type":"ref","id":"insAA","name":"One","ref":"cmpAA","x":100,"y":0}]}
        """#)
        return try PenClip.extract(nodeIDs: ["insAA"], from: source)
    }

    @discardableResult
    private func apply(_ plan: PastePlan) throws -> [String] {
        for operation in plan.operations {
            try document.apply(operation)
        }
        return plan.insertedRootIDs
    }

    @Test("Pasting on the canvas goes to the page named, by default the first")
    func canvasPage() throws {
        let clip = try PenClip.extract(nodeIDs: ["brd01"], from: document)
        let first = try #require(apply(clip.plan(into: document, at: .inPlace)).first)
        #expect(document.pageID(containing: first) == "pgOne")
        let later = try #require(apply(clip.plan(into: document, at: .inPlace, onPage: "pgTwo")).first)
        #expect(document.pageID(containing: later) == "pgTwo")
        let centered = try #require(apply(clip.plan(into: document, at: .centered(on: PenPoint(x: 0, y: 0), in: nil), onPage: "pgTwo")).first)
        #expect(document.pageID(containing: centered) == "pgTwo")
    }

    @Test("Pasting after a root of the first page stays on it, whatever page is shown")
    func afterFirstPageRoot() throws {
        let clip = try PenClip.extract(nodeIDs: ["end01"], from: document)
        let plan = try clip.plan(into: document, at: .after(siblingID: "brd01"), onPage: "pgTwo")
        let id = try #require(apply(plan).first)
        #expect(document.pageID(containing: id) == "pgOne")
        #expect(document.rootIDs(onPage: "pgOne").firstIndex(of: id) == 1)
    }

    @Test("A page that is not there is refused")
    func unknownPage() throws {
        let clip = try PenClip.extract(nodeIDs: ["brd01"], from: document)
        let error = #expect(throws: EditingError.self) { try clip.plan(into: document, at: .inPlace, onPage: "gone1") }
        #expect(error == .pageNotFound(id: "gone1"))
    }

    @Test("Paste in Place from another parent finds the board under the copy on the page named")
    func boardOnPage() throws {
        let clip = try PenClip.extract(nodeIDs: ["r0002"], from: document)
        let id = try #require(apply(clip.plan(into: document, at: .whereCopied(documentID: nil), onPage: "pgTwo")).first)
        #expect(document.parentID(of: id) == "far01")
        let other = try #require(apply(clip.plan(into: document, at: .whereCopied(documentID: nil))).first)
        #expect(document.parentID(of: other) == nil)
        #expect(document.pageID(containing: other) == "pgOne")
    }

    @Test("Connectors pasted on the canvas of a page go with their copies")
    func connectorOnCanvas() throws {
        let clip = try PenClip.extract(nodeIDs: ["r0002", "r0003"], from: document)
        let plan = try clip.plan(into: document, at: .inPlace, onPage: "pgOne")
        try apply(plan)
        let connector = try #require(plan.insertedConnectorIDs.first)
        #expect(document.pageID(containing: connector) == "pgOne")
    }

    @Test("A definition carried onto a page's canvas goes to that page")
    func carriedDefinitionOnCanvas() throws {
        try apply(instanceClip().plan(into: document, at: .inPlace, onPage: "pgTwo"))
        let definition = try #require(document.nodes.first { $0.value.common.name == "Badge" }?.key)
        #expect(document.pageID(containing: definition) == "pgTwo")
    }

    @Test("A node copied out of a board on a later page keeps the place it was drawn at")
    func extractNested() throws {
        let clip = try PenClip.extract(nodeIDs: ["r0002"], from: document)
        let root = try #require(clip.document.allPageChildren.first)
        #expect(root.common.x?.literalValue == 1050)
        #expect(root.common.y?.literalValue == 550)
        #expect(clip.origins?[root.id]?.offset == PenPoint(x: 50, y: 50))
    }

    @Test("A root copied off a later page records its place among that page's boards")
    func extractRootIndex() throws {
        let clip = try PenClip.extract(nodeIDs: ["end01"], from: document)
        let root = try #require(clip.contentIDs.first)
        #expect(clip.origins?[root]?.index == 1)
    }

    @Test("Pasting after a board of a later page lands right after it, beside it, on its page")
    func afterRoot() throws {
        let clip = try PenClip.extract(nodeIDs: ["brd01"], from: document)
        let id = try #require(apply(clip.plan(into: document, at: .after(siblingID: "far01"))).first)
        #expect(document.pageID(containing: id) == "pgTwo")
        #expect(document.rootIDs(onPage: "pgTwo").prefix(2) == ["far01", id])
        #expect(document.node(id: id)?.common.x?.literalValue == 1300 + RootOverlap.margin)
    }

    @Test("A definition carried into a board of a later page goes to that page, past its boards")
    func carriedDefinition() throws {
        let plan = try instanceClip().plan(into: document, at: .inside(containerID: "far01"))
        try apply(plan)
        let definition = try #require(document.nodes.first { $0.value.common.name == "Badge" }?.key)
        #expect(document.pageID(containing: definition) == "pgTwo")
        let x = try #require(document.node(id: definition)?.common.x?.literalValue)
        #expect(x > 2100)
    }

    @Test("Connectors copied with their ends go to the page their copies land on")
    func connectorFollowsCopies() throws {
        let clip = try PenClip.extract(nodeIDs: ["r0002", "r0003"], from: document)
        let plan = try clip.plan(into: document, at: .inside(containerID: "far01"))
        try apply(plan)
        let connector = try #require(plan.insertedConnectorIDs.first)
        #expect(document.pageID(containing: connector) == "pgTwo")
    }

    @Test("A connector pasted without its ends onto another page is left out")
    func loneConnectorElsewhere() throws {
        let clip = try PenClip.extract(nodeIDs: ["con01"], from: document)
        let plan = try clip.plan(into: document, at: .inPlace)
        #expect(plan.insertedRootIDs.isEmpty)
        #expect(plan.droppedConnectorIDs == clip.contentIDs)
        try apply(plan)
        #expect(document.rootIDs(onPage: "pgOne") == ["brd01"])
    }
}
