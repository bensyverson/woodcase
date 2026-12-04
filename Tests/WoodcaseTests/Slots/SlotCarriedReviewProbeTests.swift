//
//  SlotCarriedReviewProbeTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Review probes of commit 1d70fb9: a slot move onto the canvas reorders its operations to
/// deletes + stored + overrides, and a carried insert passes what slot content asks.
@MainActor
struct SlotCarriedReviewProbeTests {
    private static let json = #"""
    {"version":"2.26","children":[
      {"type":"variants","id":"set01","name":"Btn","reusable":{"size":["small","large"]},"children":[
        {"type":"frame","id":"vSmal","name":"S","reusable":{"size":"small"},"width":10,"height":10},
        {"type":"frame","id":"vLarg","name":"L","reusable":{"size":"large"},"width":20,"height":20}]},
      {"type":"frame","id":"Card1","name":"Card","reusable":true,"layout":"vertical","children":[
        {"type":"frame","id":"Body1","name":"Body","slot":["set01"],"layout":"vertical","width":50,"height":50}]},
      {"type":"rectangle","id":"Plain","x":0,"y":900,"width":5,"height":5},
      {"id":"Src","type":"ref","ref":"Card1","x":300,"y":0,"descendants":{"Body1":{"children":[
        {"type":"ref","id":"Stale","name":"S","ref":"set01","variant":{"size":"gone"}},
        {"type":"ref","id":"Fine1","name":"F","ref":"set01","variant":{"size":"large"}}]}}},
      {"id":"Other","type":"ref","ref":"Card1","x":600,"y":0}
    ]}
    """#

    private static let ana = PeerID(rawValue: "aaa")
    private static let bo = PeerID(rawValue: "bbb")

    private static func replica(_ peer: PeerID) throws -> EditableDocument {
        try EditableDocument(from: PenParser.parse(Data(json.utf8)), peerID: peer)
    }

    private static func bytes(_ doc: EditableDocument) throws -> String {
        try #require(String(data: PenParser.encodeForFile(doc.materialize()), encoding: .utf8))
    }

    private func plan(_ doc: EditableDocument, ids: [String], into: String?) throws -> [EditOperation] {
        try EditPlanner.planMove(
            nodeIDs: ids, into: into, at: nil, keepingDrawnPlace: nil, in: doc, layout: SlotScreenFixture.layout(of: doc)
        ).operations
    }

    @Test("A slot move onto the canvas undoes to the original bytes, reid included")
    func canvasMoveUndoes() throws {
        let doc = try Self.replica(Self.ana)
        let before = try Self.bytes(doc)
        let operations = try plan(doc, ids: ["Src/Stale", "Src/Fine1"], into: nil)
        var inverses: [[EditOperation]] = []
        for operation in operations {
            try inverses.append(doc.prepareInverse(of: operation))
            try doc.apply(operation)
        }
        #expect(try Self.bytes(doc) != before)
        try doc.replayingSettledState {
            for inverse in inverses.reversed() {
                for operation in inverse {
                    try doc.apply(operation)
                }
            }
        }
        #expect(try Self.bytes(doc) == before)
    }

    @Test("A slot move onto the canvas replays on a peer to the same bytes")
    func canvasMoveReplays() throws {
        let a = try Self.replica(Self.ana)
        let b = try Self.replica(Self.bo)
        var sent: [CRDTOperation] = []
        for operation in try plan(a, ids: ["Src/Stale", "Src/Fine1"], into: nil) {
            try sent += a.applyLocal(operation)
        }
        #expect(b.applyRemote(sent).isEmpty)
        #expect(try Self.bytes(a) == Self.bytes(b))
    }

    @Test("Typing a stale ask is refused although slot content already holds it, on any route")
    func typedStaysRefused() throws {
        let doc = try Self.replica(Self.ana)
        let ref = PenNode(
            id: "Typed", common: PenNodeCommon(name: "T"),
            kind: .ref(PenNode.RefData(ref: "set01", variant: ["size": "gone"]))
        )
        #expect(throws: EditingError.self) {
            try doc.apply(.insertNode(.init(node: ref, parentID: nil, pageID: nil)))
        }
        let viaOther = EditOperation.overrideDescendant(EditOperation.OverrideDescendant(
            refNodeID: "Other", descendantID: "Body1",
            properties: ["children": .array([.dictionary([
                "type": .string("ref"), "id": .string("New1"), "ref": .string("set01"),
                "variant": .dictionary(["size": .string("gone")]),
            ])])]
        ))
        #expect(throws: EditingError.self) { try doc.apply(viaOther) }
        let fine = EditOperation.overrideDescendant(EditOperation.OverrideDescendant(
            refNodeID: "Other", descendantID: "Body1",
            properties: ["children": .array([.dictionary([
                "type": .string("ref"), "id": .string("New1"), "ref": .string("set01"),
                "variant": .dictionary(["size": .string("small")]),
            ])])]
        ))
        try doc.apply(fine)
        let patch = EditOperation.overrideDescendant(EditOperation.OverrideDescendant(
            refNodeID: "Other", descendantID: "New1",
            properties: ["variant": .dictionary(["size": .string("gone")])]
        ))
        #expect(throws: EditingError.self) { try doc.apply(patch) }
    }

    @Test("After a stale ask is moved into a slot, a newly typed value is still refused")
    func movedThenTyped() throws {
        let doc = try Self.replica(Self.ana)
        try SlotScreenFixture.apply(plan(doc, ids: ["Src/Stale"], into: "Other/Body1"), to: doc)
        let typed = EditOperation.overrideDescendant(EditOperation.OverrideDescendant(
            refNodeID: "Other", descendantID: "Body1",
            properties: ["children": .array([.dictionary([
                "type": .string("ref"), "id": .string("Neu"), "ref": .string("set01"),
                "variant": .dictionary(["size": .string("huge")]),
            ])])]
        ))
        #expect(throws: EditingError.self) { try doc.apply(typed) }
    }

    @Test("Slot content whose local id a canvas node already has moves out under a fresh id")
    func canvasIDCollision() throws {
        let json = Self.json.replacingOccurrences(
            of: #"{"type":"rectangle","id":"Plain","#, with: #"{"type":"rectangle","id":"Stale","#
        )
        let doc = try EditableDocument(from: PenParser.parse(Data(json.utf8)))
        let count = doc.nodes.count
        let operations = try plan(doc, ids: ["Src/Stale"], into: nil)
        try SlotScreenFixture.apply(operations, to: doc)
        #expect(doc.nodes["Stale"].map { $0.id } == "Stale")
        #expect(doc.nodes.count == count + 1, "the moved content landed under a fresh id")
    }

    /// Overrides a plan writes, which must say `carried` for the guard to judge them as moved.
    private func origins(of operations: [EditOperation]) -> [EditOperation.InsertNode.Origin] {
        operations.compactMap { operation in
            guard case let .overrideDescendant(op) = operation else { return nil }
            return op.origin
        }
    }

    @Test("Every slot edit that moves content writes its overrides as carried")
    func plansSayCarried() throws {
        let doc = try Self.replica(Self.ana)
        let layout = SlotScreenFixture.layout(of: doc)
        let plans: [[EditOperation]] = try [
            plan(doc, ids: ["Src/Stale"], into: "Other/Body1"),
            plan(doc, ids: ["Src/Stale"], into: nil),
            EditPlanner.planDelete(nodeIDs: ["Src/Fine1"], in: doc).operations,
            EditPlanner.planGroup(nodeIDs: ["Src/Stale", "Src/Fine1"], kind: .frame, in: doc, layout: layout).operations,
        ]
        for operations in plans {
            let said = origins(of: operations)
            #expect(!said.isEmpty)
            #expect(said.allSatisfy { $0 == .carried })
        }
    }
}
