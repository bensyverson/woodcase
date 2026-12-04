//
//  SlotMoveIDCollisionTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A slot move whose content shares a local id with a
/// canvas node, onto the canvas and into another slot, with undo and a peer.
@MainActor
struct SlotMoveIDCollisionTests {
    private static let json = #"""
    {"version":"2.26","children":[
      {"type":"frame","id":"Card1","name":"Card","reusable":true,"layout":"vertical","children":[
        {"type":"frame","id":"Body1","name":"Body","slot":[],"layout":"vertical","width":50,"height":50}]},
      {"type":"rectangle","id":"Stale","x":0,"y":900,"width":5,"height":5},
      {"id":"Src","type":"ref","ref":"Card1","x":300,"y":0,"descendants":{"Body1":{"children":[
        {"type":"rectangle","id":"Stale","name":"S","width":4,"height":4}]}}},
      {"id":"Other","type":"ref","ref":"Card1","x":600,"y":0}
    ]}
    """#

    private static func replica(_ peer: String) throws -> EditableDocument {
        try EditableDocument(from: PenParser.parse(Data(json.utf8)), peerID: PeerID(rawValue: peer))
    }

    private static func bytes(_ doc: EditableDocument) throws -> String {
        try #require(String(data: PenParser.encodeForFile(doc.materialize()), encoding: .utf8))
    }

    private func plan(_ doc: EditableDocument, into: String?) throws -> [EditOperation] {
        try EditPlanner.planMove(
            nodeIDs: ["Src/Stale"], into: into, at: nil, keepingDrawnPlace: nil, in: doc,
            layout: SlotScreenFixture.layout(of: doc)
        ).operations
    }

    @Test("A slot-to-slot move whose local id a canvas node holds lands under a fresh id")
    func slotToSlot() throws {
        let doc = try Self.replica("aaa")
        try SlotScreenFixture.apply(plan(doc, into: "Other/Body1"), to: doc)
        let ids = try #require(SlotScreenFixture.fillIDs("Body1", of: "Other", in: doc))
        #expect(ids.count == 1)
        #expect(!ids.contains("Stale"))
    }

    @Test("A colliding slot move onto the canvas undoes to the original bytes")
    func canvasUndo() throws {
        let doc = try Self.replica("aaa")
        let before = try Self.bytes(doc)
        var inverses: [[EditOperation]] = []
        for operation in try plan(doc, into: nil) {
            try inverses.append(doc.prepareInverse(of: operation))
            try doc.apply(operation)
        }
        try doc.replayingSettledState {
            for inverse in inverses.reversed() {
                for operation in inverse {
                    try doc.apply(operation)
                }
            }
        }
        #expect(try Self.bytes(doc) == before)
    }

    @Test("A colliding slot move onto the canvas, and into a slot, replays on a peer")
    func peerReplay() throws {
        for target in [nil, "Other/Body1"] as [String?] {
            let a = try Self.replica("aaa")
            let b = try Self.replica("bbb")
            var sent: [CRDTOperation] = []
            for operation in try plan(a, into: target) {
                try sent += a.applyLocal(operation)
            }
            #expect(b.applyRemote(sent).isEmpty)
            #expect(try Self.bytes(a) == Self.bytes(b))
        }
    }
}
