//
//  SiblingAdoptionTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A sibling given its list entry leaves concurrent moves and their undo alone.
@MainActor
struct SiblingAdoptionTests {
    private static func replica(_ name: String, _ source: String) throws -> EditableDocument {
        try EditableDocument(from: PenParser.parse(Data(source.utf8)), peerID: PeerID(rawValue: name))
    }

    private static func bytes(_ document: EditableDocument) throws -> String {
        try #require(String(data: PenParser.encodeForFile(document.materialize()), encoding: .utf8))
    }

    private static func move(_ nodeID: String, into parentID: String?) -> EditOperation {
        .moveNode(.init(nodeID: nodeID, newParentID: parentID, pageID: nil))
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
