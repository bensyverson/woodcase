//
//  CollabReviewProbeTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Probes from the review of 9bcd68d and 6c29c0c.
@MainActor
struct CollabReviewProbeTests {
    private static func ids(_ document: PenDocument) -> [String] {
        var out: [String] = document.pages.map(\.id)
        func walk(_ node: PenNode) {
            out.append(node.id)
            node.kind.inlineChildren.forEach(walk)
        }
        document.pages.flatMap(\.children).forEach(walk)
        return out
    }

    private static func remote(_ payload: CRDTOperation.Payload, time: UInt64 = 50) -> CRDTOperation {
        CRDTOperation(
            id: Timestamp(time: time, peerID: PeerID(rawValue: "bo")), dependencies: VectorClock(), payload: payload
        )
    }

    @Test("A peer's tree move under an unknown parent keeps every board", arguments: ["__root__", "zzz"])
    func moveUnderUnknown(parent: String) throws {
        let document = EditableDocument(from: CRDTPagePeers.document(), peerID: PeerID(rawValue: "ana"))
        let before = Self.ids(document.materialize()).sorted()
        _ = document.applyRemote(Self.remote(.treeMove(CRDTOperation.TreeMove(nodeID: "fa1", newParentID: parent))))
        let after = document.materialize()
        #expect(Self.ids(after).sorted() == before)
        let reparsed = try PenParser.parse(PenParser.encodeCanonical(after))
        #expect(Self.ids(reparsed).sorted() == before)
    }

    @Test("A peer's page created under a node's id leaves every id once")
    func pageOverNodeID() {
        let document = EditableDocument(from: CRDTPagePeers.document(), peerID: PeerID(rawValue: "ana"))
        _ = document.applyRemote(Self.remote(.createPage(CRDTOperation.CreatePage(pageID: "ra1", name: "X", extras: PenExtras()))))
        let after = document.materialize()
        let ids = Self.ids(after)
        #expect(Set(ids).count == ids.count, "\(ids)")
    }

    @Test("A collaborative detach whose copy would hold the reserved id is refused, as a peer would refuse it")
    func detachWritesReservedID() throws {
        let json = """
        {"version": "2.26", "children": [
          {"id": "Btn", "type": "frame", "reusable": true, "width": 80, "height": 40, "children": [
            {"id": "Lbl", "type": "text", "content": "Default"}]},
          {"id": "Uin", "type": "ref", "ref": "Btn", "descendants": {"Lbl": {"type": "text", "id": "__root__", "content": "x"}}}
        ]}
        """
        let document = try EditableDocument(from: PenParser.parse(Data(json.utf8)), peerID: PeerID(rawValue: "ana"))
        let peer = try EditableDocument(from: PenParser.parse(Data(json.utf8)), peerID: PeerID(rawValue: "bo"))

        let ops = try document.applyLocal(.detachRef(EditOperation.DetachRef(refNodeID: "Uin")))

        #expect(!ops.isEmpty && document.nodes.count > 3, "the detach ran: \(document.nodes.keys.sorted())")
        #expect(document.nodes["__root__"] == nil, "the local replica holds a node under the reserved id")
        #expect(peer.applyRemote(ops).isEmpty, "a peer refuses what the local replica wrote")
    }

    @Test("A follow that renames the kept page and adds one before it loses nothing",
          arguments: ["front", "rename", "frontRename"])
    func keptFollowVariants(shape: String) throws {
        let start = PenDocument(version: "2.26", pages: [
            PenPage(id: "pgA", name: "A", children: []),
            PenPage(id: "pgB", name: "B", children: [CRDTPagePeers.rect("rb1")]),
        ])
        let sessions = ["ana", "bo"].map {
            DocumentSession(
                document: start, author: Author(name: $0, peerID: PeerID(rawValue: $0)), file: nil,
                collaborative: true, merger: .threeWay
            )
        }
        let first = try sessions[0].submit(.local(LocalEdit(operations: [.deletePage(EditOperation.DeletePage(pageID: "pgA"))])))
        let second = try sessions[1].submit(.local(LocalEdit(operations: [.deletePage(EditOperation.DeletePage(pageID: "pgB"))])))
        _ = try sessions[0].submit(.remote(second.broadcast, from: sessions[1].author))
        _ = try sessions[1].submit(.remote(first.broadcast, from: sessions[0].author))
        let file = sessions[0].document.materialize()
        let follower = DocumentSession(
            editing: sessions[0].document, author: sessions[0].author, file: nil, synced: file, merger: .threeWay
        )
        var after = file
        if shape != "rename" {
            after.pages.insert(PenPage(id: "pgNew", name: "New", children: []), at: 0)
        }
        if shape != "front" {
            after.pages[after.pages.count - 1].name = "Renamed"
        }
        let change = try follower.commitFile(after, author: nil)
        let received = try sessions[1].submit(.remote(change.broadcast, from: follower.author))
        #expect(received.rejected.isEmpty)
        #expect(follower.document.materialize() == after)
        #expect(sessions[1].document.materialize() == after)
    }

    @Test("A peer applying the ops of a detaching delete over mutually dependent fills ends with the same document",
          arguments: ["Aaa", "Zed"])
    func fillOrderPeerConverges(outerName: String) throws {
        let json = """
        {"version": "2.26", "children": [
          {"id": "Bt2", "type": "frame", "reusable": true, "width": 40, "height": 20},
          {"id": "Box", "type": "frame", "reusable": true, "children": [
            {"id": "Hol", "type": "frame", "slot": [], "width": 200, "height": 80}]},
          {"id": "Pee", "type": "frame", "name": "Pee", "reusable": true, "children": [
            {"id": "Hst", "type": "ref", "ref": "Box", "descendants": {"Hol": {"children": [
              {"id": "Fff", "type": "ref", "ref": "Bt2"}]}}}]},
          {"id": "Wee", "type": "frame", "reusable": true, "children": [
            {"id": "Hhh", "type": "ref", "ref": "Pee", "descendants": {"Fff":
              {"type": "frame", "id": "Cpy", "width": 60, "height": 30}}}]},
          {"id": "Uwee", "name": "\(outerName)", "type": "ref", "ref": "Wee", "descendants": {"Cpy":
            {"type": "ref", "id": "Rpl", "ref": "Bt2", "width": 44}}}
        ]}
        """
        let doc = try PenParser.parse(Data(json.utf8))
        let ana = EditableDocument(from: doc, peerID: PeerID(rawValue: "ana"))
        let bo = EditableDocument(from: doc, peerID: PeerID(rawValue: "bo"))
        let ops = try ana.applyLocal(.deleteNode(.init(nodeID: "Bt2", instances: .detach)))
        #expect(bo.applyRemote(ops).isEmpty)
        let a = try String(decoding: PenParser.encodeCanonical(ana.materialize()), as: UTF8.self)
        let b = try String(decoding: PenParser.encodeCanonical(bo.materialize()), as: UTF8.self)
        #expect(a == b)
    }
}
