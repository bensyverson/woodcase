//
//  CollaborativeReplaceTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A collaborative replace is judged once, as a whole, as a local one is: the primitives
/// it breaks into are not refused for a state it only passes through.
@MainActor
struct CollaborativeReplaceTests {
    /// A frame `host1` holding a component and then its instance, and a second pair
    /// pointing at each other's components across two sibling frames.
    private static func document() -> PenDocument {
        var component = CRDTPagePeers.frame("cmp01", [CRDTPagePeers.rect("lbl01")])
        component.common.reusable = true
        var left = CRDTPagePeers.frame("left1", [])
        left.common.reusable = true
        var right = CRDTPagePeers.frame("rght1", [])
        right.common.reusable = true
        func instance(_ id: String, of target: String) -> PenNode {
            PenNode(id: id, common: PenNodeCommon(), kind: .ref(PenNode.RefData(ref: target)))
        }
        return PenDocument(version: "2.26", children: [
            CRDTPagePeers.frame("host1", [component, instance("ins01", of: "cmp01")]),
            CRDTPagePeers.frame("host2", [
                CRDTPagePeers.frame("boxA1", [left, instance("insR1", of: "rght1")]),
                CRDTPagePeers.frame("boxB1", [right, instance("insL1", of: "left1")]),
            ]),
        ])
    }

    @Test("A replace of a frame holding a component and then its instance applies and replicates",
          arguments: ["host1", "host2"])
    func replaceDropsComponentAndInstance(host: String) throws {
        let peers = CRDTPagePeers(document: Self.document())
        let replacement = CRDTPagePeers.frame(host, [CRDTPagePeers.rect("fresh")])

        try peers.edit(0, .replaceSubtree(EditOperation.ReplaceSubtree(node: replacement)))
        try peers.sync()

        #expect(peers[0].children[host] == ["fresh"])
        #expect(peers[1].children[host] == ["fresh"])
        try peers.expectConverged()

        let alone = EditableDocument(from: Self.document())
        try alone.apply(.replaceSubtree(EditOperation.ReplaceSubtree(node: replacement)))
        #expect(try String(decoding: PenParser.encodeCanonical(alone.materialize()), as: UTF8.self) == peers.bytes(0))

        let undo = try peers.submit(.undo, on: 0)
        #expect(undo.unrestored.isEmpty)
        try peers.sync()
        #expect(peers[1].nodes["fresh"] == nil)
        try peers.expectConverged()
    }

    @Test("A replace that keeps a component and its instance in another order replicates")
    func replaceKeepsThem() throws {
        let peers = CRDTPagePeers(document: Self.document())
        var host = try peers[0].materializeSubtree(rootID: "host1")
        host.kind = host.kind.withChildren(host.kind.inlineChildren.reversed())

        try peers.edit(0, .replaceSubtree(EditOperation.ReplaceSubtree(node: host)))
        try peers.sync()

        #expect(peers[1].children["host1"] == ["ins01", "cmp01"])
        try peers.expectConverged()
    }

    @Test("A replace the whole accepts is not refused for a state it passes through", arguments: ["toSet", "fromSet"])
    func replaceAcrossVariantSets(shape: String) throws {
        let document = try PenParser.parse(Data(#"""
        {"version":"2.26","children":[{"type":"page","id":"pgA","name":"A","children":[
        {"type":"frame","id":"plain","width":10,"height":10,"children":[]},
        {"type":"variants","id":"set01","reusable":{"size":["s","l"]},"children":[
          {"type":"frame","id":"vS","reusable":{"size":"s"},"width":4,"height":4},
          {"type":"frame","id":"vL","reusable":{"size":"l"},"width":8,"height":8}]}]}]}
        """#.utf8))
        let boards = try #require(EditableDocument(from: document).materialize().pages.first?.children)
        let plain = try #require(boards.first { $0.id == "plain" })
        let set = try #require(boards.first { $0.id == "set01" })
        let replacement: PenNode
        if shape == "toSet" {
            let variants = set.kind.inlineChildren.map {
                PenNode(id: "n\($0.id)", common: $0.common, kind: $0.kind, extras: $0.extras)
            }
            replacement = PenNode(id: "plain", common: set.common, kind: set.kind.withChildren(variants), extras: set.extras)
        } else {
            var common = plain.common
            common.reusable = true
            replacement = PenNode(id: "set01", common: common, kind: plain.kind)
        }
        let operation = EditOperation.replaceSubtree(EditOperation.ReplaceSubtree(node: replacement))
        let alone = EditableDocument(from: document)
        try alone.apply(operation)
        let shared = EditableDocument(from: document, peerID: PeerID(rawValue: "ana"))
        let peer = EditableDocument(from: document, peerID: PeerID(rawValue: "bo"))

        try peer.applyRemote(shared.applyLocal(operation))

        #expect(shared.materialize() == alone.materialize())
        #expect(peer.materialize() == alone.materialize())
    }
}
