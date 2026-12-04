//
//  ComponentDeleteReviewTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Deletes of components used elsewhere, where the components nest, an editor selects
/// slot content too, or what moves holds a lock.
@MainActor
struct ComponentDeleteReviewTests {
    /// `Home` holds an instance of `Lib`, with an override and a connector reaching the
    /// `Dot` that `Lib` places; `Lib` and `Dot` are on `Parts`. `Card` places `Dot` too,
    /// and `Use` overrides it there. `Extra` holds a component with a locked label.
    private static let pages = #"""
    {"type":"page","id":"pgOne","name":"Home","children":[
     {"type":"ref","id":"ins01","name":"L","ref":"lib01","x":0,"y":0},
     {"type":"frame","id":"brd01","name":"Board","x":500,"y":0,"width":80,"height":40},
     {"type":"connection","id":"con01","name":"W",
      "source":{"path":"ins01/use01/dtx01","anchor":"right"},"target":{"path":"brd01","anchor":"left"}},
     {"type":"frame","id":"crd01","name":"Card","reusable":true,"x":0,"y":500,"width":100,"height":100,"children":[
      {"type":"ref","id":"nst01","name":"Nested","ref":"dot01","x":0,"y":0}]},
     {"type":"ref","id":"use02","name":"Use","ref":"crd01","x":300,"y":500,
      "descendants":{"nst01/dtx01":{"content":"CUSTOM"}}},
     {"type":"frame","id":"hld01","name":"Holder","reusable":true,"x":900,"y":0,"width":50,"height":50,"children":[
      {"type":"frame","id":"slt01","name":"Slot","slot":[],"width":40,"height":40,"children":[]}]},
     {"type":"ref","id":"hst01","name":"Host","ref":"hld01","x":1100,"y":0,
      "descendants":{"slt01":{"children":[{"type":"rectangle","id":"rec01","name":"R","width":5,"height":5}]}}},
     {"type":"ref","id":"ins03","name":"Go","ref":"cmp01","x":1300,"y":0}]},
    {"type":"page","id":"pgTwo","name":"Parts","children":[
     {"type":"frame","id":"lib01","name":"Lib","reusable":true,"x":0,"y":0,"width":300,"height":300,"children":[
      {"type":"frame","id":"dot01","name":"Dot","reusable":true,"width":80,"height":40,"children":[
       {"type":"text","id":"dtx01","name":"T","content":"Default","fill":"#000000"}]},
      {"type":"ref","id":"use01","name":"U","ref":"dot01"}]}]},
    {"type":"page","id":"pgTri","name":"Extra","children":[
     {"type":"frame","id":"cmp01","name":"Button","reusable":true,"x":400,"y":0,"width":80,"height":40,"children":[
      {"type":"text","id":"lbl01","name":"Label","content":"x","fill":"#000000",
       "metadata":{"type":"woodcase","woodcase":{"locked":true}}}]}]}
    """#

    private let document: EditableDocument

    init() throws {
        document = try PageAddressFixture.document(pages: Self.pages)
    }

    private func apply(_ plan: DeletionPlan) throws {
        try PageVerbFixture.apply(plan.operations, to: document)
    }

    private func connectorSourceResolves() throws -> Bool {
        guard case let .connection(data) = document.node(id: "con01")?.kind else { return false }
        _ = try document.resolve(data.source.path)
        return true
    }

    @Test("Detaching a page delete keeps a connector into a component nested in the instance's component")
    func nestedConnectorOnPageDelete() throws {
        let plan = try EditPlanner.planDeletePage(
            "pgTwo", components: .detach, in: document, layout: PageVerbFixture.layout(document)
        )
        #expect(!plan.connectorIDs.contains("con01"))
        try apply(plan)
        #expect(try connectorSourceResolves())
    }

    @Test("Detaching a board delete keeps a connector into a component nested in the instance's component")
    func nestedConnectorOnBoardDelete() throws {
        let plan = try EditPlanner.planDelete(
            nodeIDs: ["lib01"], components: .detach, in: document, layout: PageVerbFixture.layout(document)
        )
        #expect(!plan.connectorIDs.contains("con01"))
        try apply(plan)
        #expect(try connectorSourceResolves())
    }

    @Test("Detaching keeps an override an instance writes into a nested ref that is detached")
    func overrideThroughDetachedNestedRef() throws {
        let plan = try EditPlanner.planDeletePage(
            "pgTwo", components: .detach, in: document, layout: PageVerbFixture.layout(document)
        )
        try apply(plan)
        let expanded = try PenParser.encodeCanonical(document.expandedDocument().0)
        #expect(String(decoding: expanded, as: UTF8.self).contains("CUSTOM"))
    }

    @Test("A selection of slot content and a used component takes the detach choice")
    func mixedSlotSelection() throws {
        let plan = try EditPlanner.planDelete(
            nodeIDs: ["hst01/rec01", "lib01"], components: .detach, in: document,
            layout: PageVerbFixture.layout(document)
        )
        try apply(plan)
        #expect(document.node(id: "lib01") == nil)
        #expect(Set(plan.detachedInstanceIDs) == ["ins01", "nst01"])
        #expect(throws: (any Error).self) { try document.resolve("hst01/rec01") }
    }

    @Test("A selection of slot content and a used component takes the move choice")
    func mixedSlotSelectionMoving() throws {
        let plan = try EditPlanner.planDelete(
            nodeIDs: ["hst01/rec01", "lib01"], components: .move, in: document,
            layout: PageVerbFixture.layout(document)
        )
        try apply(plan)
        #expect(plan.movedComponentIDs == ["lib01"])
        #expect(document.pageID(containing: "lib01") == "pgOne")
        #expect(throws: (any Error).self) { try document.resolve("hst01/rec01") }
    }

    @Test("A used component holding a locked node moves, since nothing is removed")
    func moveBoardHoldingLock() throws {
        let plan = try EditPlanner.planDelete(
            nodeIDs: ["cmp01"], components: .move, in: document, layout: PageVerbFixture.layout(document)
        )
        try apply(plan)
        #expect(document.pageID(containing: "cmp01") == "pgOne")
    }

    /// Puts the locked component of `Extra` inside a board there.
    private func boxUp() throws {
        try document.apply(.insertNode(.init(
            node: PenNode(id: "box01", common: PenNodeCommon(name: "Case"), kind: .frame(.init())), pageID: "pgTri"
        )))
        try document.apply(.moveNode(.init(nodeID: "cmp01", newParentID: "box01", pageID: nil)))
    }

    @Test("A board delete moves a component holding a locked node out of its way, in one session edit")
    func moveOutOfBoardHoldingLock() throws {
        try boxUp()
        let session = DocumentSession(
            document: document.materialize(), author: Author(name: "ana", peerID: PeerID(rawValue: "ana"))
        )
        let plan = try EditPlanner.planDelete(
            nodeIDs: ["box01"], components: .move, in: session.document, layout: PageVerbFixture.layout(session.document)
        )
        _ = try session.submit(.local(LocalEdit(operations: plan.operations)))
        #expect(session.document.node(id: "box01") == nil)
        #expect(session.document.pageID(containing: "lbl01") == "pgOne")
    }

    @Test("A locked node the delete would remove, and a page holding one, are still refused")
    func removedLockStillRefused() throws {
        try boxUp()
        expectRefusal("nodeLocked") {
            try EditPlanner.planDelete(
                nodeIDs: ["box01"], components: .detach, in: document, layout: PageVerbFixture.layout(document)
            )
        }
        expectRefusal("nodeLocked") {
            try EditPlanner.planDeletePage(
                "pgTri", components: .move, in: document, layout: PageVerbFixture.layout(document)
            )
        }
        try document.apply(.insertNode(.init(
            node: PenNode(
                id: "pin01",
                common: PenNodeCommon(
                    name: "Pin", metadata: ["type": .string("woodcase"), "woodcase": .dictionary(["locked": .bool(true)])]
                ),
                kind: .rectangle(.init())
            ),
            parentID: "box01", pageID: nil
        )))
        expectRefusal("nodeLocked") {
            try EditPlanner.planDelete(
                nodeIDs: ["box01"], components: .move, in: document, layout: PageVerbFixture.layout(document)
            )
        }
    }
}
