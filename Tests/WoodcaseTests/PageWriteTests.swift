//
//  PageWriteTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Writes to a document of several pages: a page stands where a parent does, root-level
/// writes default to the first page, placement is per page, and connectors follow their
/// boards.
@MainActor
struct PageWriteTests {
    /// Two pages. `Home` holds `One` and `Two` joined by `con01`; `Parts` holds `Far`.
    private static let pages = #"""
    {"type":"page","id":"pgOne","name":"Home","children":[
     {"type":"frame","id":"one01","name":"One","x":0,"y":0,"width":100,"height":100},
     {"type":"frame","id":"two01","name":"Two","x":500,"y":0,"width":100,"height":100},
     {"type":"connection","id":"con01","source":{"path":"one01","anchor":"right"},"target":{"path":"two01","anchor":"left"}}]},
    {"type":"page","id":"pgTwo","name":"Parts","children":[
     {"type":"frame","id":"far01","name":"Far","x":2000,"y":30,"width":100,"height":100}]}
    """#

    private let document: EditableDocument

    init() throws {
        document = try PageAddressFixture.document(pages: Self.pages)
    }

    @discardableResult
    private func run(_ line: String, in document: EditableDocument) throws -> BatchLineResult {
        let operation = try JSONDecoder().decode(BatchOperation.self, from: Data(line.utf8))
        return try BatchApplier.applyOne(operation, to: document)
    }

    private func connections(onPage page: String) -> [String] {
        document.rootIDs(onPage: page).filter {
            if case .connection = document.node(id: $0)?.kind {
                return true
            }
            return false
        }
    }

    private static let box = #""node":{"type":"frame","id":"new01","name":"New","width":10,"height":10}"#

    @Test("add: `document` is the first page, a page's name or id that page, each placed among its own boards")
    func add() throws {
        try run(#"{"op":"add","parent":"document",\#(Self.box)}"#, in: document)
        #expect(document.pageID(containing: "new01") == "pgOne")
        for parent in ["Parts", "pgTwo", "#pgTwo"] {
            let fresh = try PageAddressFixture.document(pages: Self.pages)
            try run(#"{"op":"add","parent":"\#(parent)",\#(Self.box)}"#, in: fresh)
            #expect(fresh.rootIDs(onPage: "pgTwo") == ["far01", "new01"], "\(parent)")
            #expect(fresh.node(id: "new01")?.common.x == .literal(2100 + RootOverlap.margin), "\(parent)")
            #expect(fresh.node(id: "new01")?.common.y == .literal(30), "\(parent)")
        }
    }

    @Test("add under a node of a later page goes there")
    func addNested() throws {
        try run(#"{"op":"add","parent":"Parts/Far",\#(Self.box)}"#, in: document)
        #expect(document.parentID(of: "new01") == "far01")
    }

    @Test("A page's revision guards a write into it, as `rev` and as a guard")
    func guarded() throws {
        let rev = try #require(document.revision(of: "pgTwo"))
        #expect(throws: (any Error).self) {
            try run(#"{"op":"add","parent":"Parts","rev":"0000000000000000",\#(Self.box)}"#, in: document)
        }
        #expect(throws: (any Error).self) {
            try run(#"{"op":"add","parent":"Parts","guard":{"node":"Parts","rev":"0000000000000000"},\#(Self.box)}"#, in: document)
        }
        try run(#"{"op":"add","parent":"Parts","rev":"\#(rev)","guard":{"node":"Parts","rev":"\#(rev)"},\#(Self.box)}"#, in: document)
        #expect(document.pageID(containing: "new01") == "pgTwo")
    }

    @Test("cp defaults to the first page, and its carried connectors go where the copy goes")
    func copy() throws {
        try run(#"{"op":"add","parent":"Parts","node":{"type":"frame","id":"box01","name":"Box","width":900,"height":200,"layout":"none","children":[{"type":"frame","id":"in001","name":"A","width":1,"height":1},{"type":"frame","id":"in002","name":"B","width":1,"height":1}]}}"#, in: document)
        try document.apply(.insertNode(EditOperation.InsertNode(
            node: PenNode(id: "con02", common: PenNodeCommon(), kind: .connection(PenNode.ConnectionData(
                source: .init(path: "in001", anchor: .right), target: .init(path: "in002", anchor: .left)
            ))),
            pageID: "pgTwo"
        )))
        let first = try run(#"{"op":"cp","source":"Parts/Box"}"#, in: document)
        let copy = try #require(first.created.first?.id)
        #expect(document.pageID(containing: copy) == "pgOne")
        #expect(connections(onPage: "pgOne").count == 2)
        let second = try run(#"{"op":"cp","source":"One","parent":"Parts"}"#, in: document)
        #expect(try document.pageID(containing: #require(second.created.first?.id)) == "pgTwo")
        #expect(connections(onPage: "pgTwo") == ["con02"])
    }

    @Test("mv to a page moves the board, keeping its place where that is free")
    func moveToPage() throws {
        try run(#"{"op":"mv","target":"Two","parent":"Parts"}"#, in: document)
        #expect(document.rootIDs(onPage: "pgTwo") == ["far01", "two01"])
        #expect(document.node(id: "two01")?.common.x == .literal(500))
    }

    @Test("mv to a page places a board that would cover another")
    func moveOntoAnother() throws {
        try document.apply(.setProperties(EditOperation.SetProperties(
            nodeID: "two01", properties: ["common.x": .int(2010), "common.y": .int(40)]
        )))
        let result = try run(#"{"op":"mv","target":"Two","parent":"Parts"}"#, in: document)
        #expect(document.node(id: "two01")?.common.x == .literal(2100 + RootOverlap.margin))
        #expect(result.divergences.contains { $0.kind == .rootPlacement })
    }

    @Test("Connectors enclosed by a moved board follow it to its page")
    func connectorsFollow() throws {
        try run(#"{"op":"add","parent":"One","node":{"type":"frame","id":"in001","name":"A","width":1,"height":1}}"#, in: document)
        try run(#"{"op":"add","parent":"One","node":{"type":"frame","id":"in002","name":"B","width":1,"height":1}}"#, in: document)
        try document.apply(.insertNode(EditOperation.InsertNode(
            node: PenNode(id: "con02", common: PenNodeCommon(), kind: .connection(PenNode.ConnectionData(
                source: .init(path: "in001", anchor: .right), target: .init(path: "in002", anchor: .left)
            ))),
            pageID: "pgOne"
        )))
        let result = try run(#"{"op":"mv","target":"One","parent":"Parts"}"#, in: document)
        #expect(connections(onPage: "pgTwo") == ["con02"])
        // con01 has one end left behind, which the move says.
        #expect(connections(onPage: "pgOne") == ["con01"])
        #expect(result.divergences.contains { $0.kind == .splitConnectors })
    }

    @Test("mv to `document` leaves a board on its page; a nested node surfaces on its own page")
    func moveToDocument() throws {
        try run(#"{"op":"mv","target":"Parts/Far","parent":"document"}"#, in: document)
        #expect(document.pageID(containing: "far01") == "pgTwo")
        try run(#"{"op":"add","parent":"Parts/Far",\#(Self.box)}"#, in: document)
        try run(#"{"op":"mv","target":"new01","parent":"document"}"#, in: document)
        #expect(document.pageID(containing: "new01") == "pgTwo")
    }

    @Test("Duplicating a later page's boards keeps their connector copies on that page")
    func duplicate() throws {
        try run(#"{"op":"mv","target":"Two","parent":"Parts"}"#, in: document)
        try run(#"{"op":"mv","target":"One","parent":"Parts"}"#, in: document)
        try document.apply(.moveNode(EditOperation.MoveNode(nodeID: "con01", pageID: "pgTwo")))
        let plan = try EditPlanner.planDuplicate(nodeIDs: ["one01", "two01"], in: document)
        for operation in plan.operations {
            try document.apply(operation)
        }
        #expect(connections(onPage: "pgTwo").count == 2)
        #expect(connections(onPage: "pgOne").isEmpty)
    }

    @Test("Grouping boards of different pages is refused")
    func groupAcrossPages() throws {
        let layout = PenLayoutState(document: PenVariableResolver.resolve(document.expandedDocument().0))
        #expect(throws: EditRefusal.self) {
            try EditPlanner.planGroup(nodeIDs: ["one01", "far01"], kind: .group, in: document, layout: layout)
        }
    }

    @Test("planInsert at the canvas takes the page to insert on")
    func insertOnPage() throws {
        let node = PenNode(id: "new01", common: PenNodeCommon(name: "New"), kind: .group(PenNode.GroupData()))
        let plan = try EditPlanner.planInsert([node], into: nil, at: nil, onPage: "pgTwo", in: document)
        for operation in plan.operations {
            try document.apply(operation)
        }
        #expect(document.pageID(containing: "new01") == "pgTwo")
    }
}
