//
//  CRDTReviewProbeTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Review probes for replica convergence.
@MainActor
struct CRDTReviewProbeTests {
    private static func replica(_ name: String, _ source: String) throws -> EditableDocument {
        try EditableDocument(from: PenParser.parse(Data(source.utf8)), peerID: PeerID(rawValue: name))
    }

    private static func bytes(_ document: EditableDocument) throws -> String {
        try #require(String(data: PenParser.encodeForFile(document.materialize()), encoding: .utf8))
    }

    private static func move(_ nodeID: String, into parentID: String?) -> EditOperation {
        .moveNode(.init(nodeID: nodeID, newParentID: parentID, pageID: nil))
    }

    @Test(
        "A move the tree refuses because of a deleted ancestor leaves the author agreeing with its peers",
        .disabled("Review of e5d3df0: the author keeps a move its peers refuse until another remote batch arrives")
    )
    func moveUnderOrphan() throws {
        let source = #"""
        {"version":"2.26","children":[
         {"type":"frame","id":"frmY1","width":10,"height":10,"children":[]},
         {"type":"frame","id":"frmD1","width":10,"height":10,"children":[]},
         {"type":"frame","id":"frmX1","width":10,"height":10,"children":[]}]}
        """#
        let a = try Self.replica("peerA", source)
        let b = try Self.replica("peerB", source)
        let moves = try a.applyLocal(Self.move("frmX1", into: "frmD1")) + a.applyLocal(Self.move("frmD1", into: "frmY1"))
        let delete = try b.applyLocal(.deleteNode(.init(nodeID: "frmD1")))
        a.applyRemote(delete)
        b.applyRemote(moves)
        try #require(try Self.bytes(a) == Self.bytes(b))
        try #require(a.parents["frmX1"] == nil)

        // frmX1 reads at the root; the tree still holds it under frmD1, under frmY1.
        try b.applyRemote(a.applyLocal(Self.move("frmY1", into: "frmX1")))

        #expect(a.parents["frmY1"] == b.parents["frmY1"])
        #expect(try Self.bytes(a) == Self.bytes(b))
    }

    @Test(
        "A property write survives a peer's retype away and back, in either delivery order",
        .disabled("Review of e5d3df0: a kept write is dropped when it passes through a kind without its path")
    )
    func writeThroughRetypes() throws {
        let source = #"""
        {"version":"2.26","children":[{"type":"rectangle","id":"rec01","width":1,"height":1}]}
        """#
        let retyper = try Self.replica("peerA", source)
        let writer = try Self.replica("peerB", source)
        let early = try Self.replica("peerC", source)
        let late = try Self.replica("peerD", source)

        let retypes = try retyper.applyLocal(.updateKind(.init(nodeID: "rec01", kind: .group(PenNode.GroupData()))))
            + retyper.applyLocal(.updateKind(.init(nodeID: "rec01", kind: .rectangle(PenNode.RectangleData(width: .fixed(5))))))
        // Later in Lamport time than both retypes.
        var write: [CRDTOperation] = []
        for width in 2 ... 30 {
            write += try writer.applyLocal(.setProperties(.init(nodeID: "rec01", properties: ["kind.width": .int(width)])))
        }

        early.applyRemote(write)
        early.applyRemote(retypes)
        late.applyRemote(retypes)
        late.applyRemote(write)
        retyper.applyRemote(write)
        writer.applyRemote(retypes)

        #expect(try Self.bytes(early) == Self.bytes(late))
        #expect(try Self.bytes(retyper) == Self.bytes(writer))
    }

    @Test("Giving a sibling its entry does not overrule a peer's concurrent move of that sibling")
    func adoptionBesideConcurrentMove() throws {
        let source = #"""
        {"version":"2.26","children":[
         {"type":"frame","id":"boxA1","width":10,"height":10,"children":[]},
         {"type":"frame","id":"boxB1","width":10,"height":10,"children":[]},
         {"type":"rectangle","id":"orph1","width":1,"height":1},
         {"type":"rectangle","id":"orph2","width":1,"height":1}]}
        """#
        let a = try Self.replica("peerA", source)
        let b = try Self.replica("peerB", source)
        let moves = try a.applyLocal(Self.move("orph1", into: "boxA1")) + a.applyLocal(Self.move("orph2", into: "boxA1"))
        let delete = try b.applyLocal(.deleteNode(.init(nodeID: "boxA1")))
        a.applyRemote(delete)
        b.applyRemote(moves)
        try #require(try Self.bytes(a) == Self.bytes(b))

        // A appends at the root, giving both orphans root entries, while B moves one away.
        let insert = try a.applyLocal(.insertNode(.init(
            node: PenNode(id: "new01", common: PenNodeCommon(), kind: .rectangle(PenNode.RectangleData())), parentID: nil, pageID: nil
        )))
        let away = try b.applyLocal(Self.move("orph1", into: "boxB1"))
        a.applyRemote(away)
        b.applyRemote(insert)

        #expect(try Self.bytes(a) == Self.bytes(b))
        #expect(a.parents["orph1"] == "boxB1")
        #expect(b.parents["orph1"] == "boxB1")
    }

    @Test("An undo of a move is not refused because a peer's insert gave the moved node its entry", arguments: [false, true])
    func undoBesideAdoption(peerInserts: Bool) throws {
        let source = #"""
        {"version":"2.26","children":[
         {"type":"frame","id":"boxA1","width":10,"height":10,"children":[]},
         {"type":"frame","id":"boxB1","width":10,"height":10,"children":[]},
         {"type":"rectangle","id":"orph1","width":1,"height":1}]}
        """#
        let seed = try PenParser.parse(Data(source.utf8))
        let ana = Author(name: "ana", peerID: PeerID(rawValue: "peerA"))
        let bo = Author(name: "bo", peerID: PeerID(rawValue: "peerB"))
        let a = DocumentSession(document: seed, author: ana, file: nil, collaborative: true)
        let b = DocumentSession(document: seed, author: bo, file: nil, collaborative: true)
        let moved = try a.submit(.local(LocalEdit(operations: [Self.move("orph1", into: "boxA1")]))).broadcast
        let deleted = try b.submit(.local(LocalEdit(operations: [.deleteNode(.init(nodeID: "boxA1"))]))).broadcast
        try a.submit(.remote(deleted, from: bo))
        try b.submit(.remote(moved, from: ana))

        let away = try b.submit(.local(LocalEdit(operations: [Self.move("orph1", into: "boxB1")]))).broadcast
        if peerInserts {
            let insert = try a.submit(.local(LocalEdit(operations: [.insertNode(.init(
                node: PenNode(id: "new01", common: PenNodeCommon(), kind: .rectangle(PenNode.RectangleData())), parentID: nil, pageID: nil
            ))]))).broadcast
            try b.submit(.remote(insert, from: ana))
        }
        try a.submit(.remote(away, from: bo))

        try b.submit(.undo)
        #expect(b.document.parents["orph1"] == nil)
    }
}
