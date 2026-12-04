//
//  ReplicatedCycleMoveTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A move the replicated tree would refuse as a loop is refused before the author makes
/// it, even where the loop runs through a deleted container and so cannot be seen.
@MainActor
struct ReplicatedCycleMoveTests {
    private static let source = #"""
    {"version":"2.26","children":[
     {"type":"frame","id":"frmY1","width":10,"height":10,"children":[]},
     {"type":"frame","id":"frmD1","width":10,"height":10,"children":[]},
     {"type":"frame","id":"frmX1","width":10,"height":10,"children":[]},
     {"type":"frame","id":"frmE1","width":10,"height":10},
     {"type":"frame","id":"frmP1","width":10,"height":10,"children":[
      {"type":"frame","id":"frmQ1","width":10,"height":10,"children":[]}]}]}
    """#

    private static let ana = Author(name: "ana", peerID: PeerID(rawValue: "peerA"))
    private static let bo = Author(name: "bo", peerID: PeerID(rawValue: "peerB"))
    private static let cy = Author(name: "cy", peerID: PeerID(rawValue: "peerC"))

    private static func seed() throws -> PenDocument {
        try PenParser.parse(Data(source.utf8))
    }

    private static func replica(_ author: Author) throws -> EditableDocument {
        try EditableDocument(from: seed(), peerID: author.peerID)
    }

    private static func session(_ author: Author) throws -> DocumentSession {
        try DocumentSession(document: seed(), author: author, file: nil, collaborative: true)
    }

    private static func bytes(_ document: EditableDocument) throws -> String {
        try #require(String(data: PenParser.encodeForFile(document.materialize()), encoding: .utf8))
    }

    private static func move(_ nodeID: String, into parentID: String?) -> EditOperation {
        .moveNode(.init(nodeID: nodeID, newParentID: parentID, pageID: nil))
    }

    /// Ana moves X into D and D into Y while Bo deletes D: X reads at the root, and the
    /// tree still holds it under D, under Y.
    private static func orphaned() throws -> (a: EditableDocument, b: EditableDocument) {
        let a = try replica(ana)
        let b = try replica(bo)
        let moves = try a.applyLocal(move("frmX1", into: "frmD1")) + a.applyLocal(move("frmD1", into: "frmY1"))
        let delete = try b.applyLocal(.deleteNode(.init(nodeID: "frmD1")))
        a.applyRemote(delete)
        b.applyRemote(moves)
        try #require(try bytes(a) == bytes(b))
        try #require(a.parents["frmX1"] == nil)
        return (a, b)
    }

    @Test("A move under a node the tree holds inside the moved one is refused, writing and logging nothing")
    func refused() throws {
        let (a, b) = try Self.orphaned()
        let before = try Self.bytes(a)
        let clock = try #require(a.crdtDocument).operationLog.vectorClock

        #expect(throws: EditingError.wouldCreateReplicatedCycle(nodeID: "frmY1", targetParentID: "frmX1")) {
            try a.applyLocal(Self.move("frmY1", into: "frmX1"))
        }

        #expect(try Self.bytes(a) == before)
        #expect(a.crdtDocument?.operationLog.vectorClock == clock)
        #expect(try Self.bytes(a) == Self.bytes(b))
    }

    @Test("A session's edit holding such a move lands none of its operations")
    func sessionEditIsWhole() throws {
        let a = try Self.session(Self.ana)
        let b = try Self.session(Self.bo)
        let moved = try a.submit(.local(LocalEdit(operations: [Self.move("frmX1", into: "frmD1"), Self.move("frmD1", into: "frmY1")]))).broadcast
        let deleted = try b.submit(.local(LocalEdit(operations: [.deleteNode(.init(nodeID: "frmD1"))]))).broadcast
        try a.submit(.remote(deleted, from: Self.bo))
        try b.submit(.remote(moved, from: Self.ana))
        let before = try Self.bytes(a.document)

        #expect(throws: EditingError.wouldCreateReplicatedCycle(nodeID: "frmY1", targetParentID: "frmX1")) {
            try a.submit(.local(LocalEdit(operations: [Self.move("frmQ1", into: nil), Self.move("frmY1", into: "frmX1")])))
        }

        #expect(try Self.bytes(a.document) == before)
    }

    @Test("Undoing a move that a peer's move now makes a loop keeps the peer's, rather than failing")
    func undoKeepsAVisibleLoop() throws {
        let a = try Self.session(Self.ana)
        let b = try Self.session(Self.bo)
        try b.submit(.remote(a.submit(.local(LocalEdit(operations: [Self.move("frmQ1", into: nil)]))).broadcast, from: Self.ana))
        try a.submit(.remote(b.submit(.local(LocalEdit(operations: [Self.move("frmP1", into: "frmQ1")]))).broadcast, from: Self.bo))

        let undone = try a.submit(.undo)

        #expect(undone.kept.map(\.author) == [Self.bo])
        #expect(a.document.parents["frmP1"] == "frmQ1")
        #expect(a.document.parents["frmQ1"] == nil)
    }

    @Test("Undoing a move that a deleted container now makes a loop keeps the peer's, rather than failing")
    func undoKeepsAHiddenLoop() throws {
        let a = try Self.session(Self.ana)
        let b = try Self.session(Self.bo)
        let c = try Self.session(Self.cy)
        // Ana takes Q out of P.
        let out = try a.submit(.local(LocalEdit(operations: [Self.move("frmQ1", into: nil)]))).broadcast
        try b.submit(.remote(out, from: Self.ana))
        try c.submit(.remote(out, from: Self.ana))
        // Bo moves P into D and D into Q, while Cy deletes D.
        let moved = try b.submit(.local(LocalEdit(operations: [Self.move("frmP1", into: "frmD1"), Self.move("frmD1", into: "frmQ1")]))).broadcast
        let deleted = try c.submit(.local(LocalEdit(operations: [.deleteNode(.init(nodeID: "frmD1"))]))).broadcast
        try a.submit(.remote(moved, from: Self.bo))
        try a.submit(.remote(deleted, from: Self.cy))
        try #require(a.document.parents["frmP1"] == nil)

        let undone = try a.submit(.undo)

        // Bo placed both containers of the loop; Cy, deleting one, wrote its place too.
        #expect(Set(undone.kept.map(\.author)).contains(Self.bo))
        #expect(undone.kept.map(\.key).contains(.placement(node: "frmP1")))
        #expect(a.document.parents["frmQ1"] == nil)
    }

    @Test("Redoing a move into a frame without a children list that now loops keeps the peer's")
    func redoKeepsALoopPastTheListStep() throws {
        let a = try Self.session(Self.ana)
        let b = try Self.session(Self.bo)
        try b.submit(.remote(a.submit(.local(LocalEdit(operations: [Self.move("frmX1", into: "frmE1")]))).broadcast, from: Self.ana))
        try b.submit(.remote(a.submit(.undo).broadcast, from: Self.ana))
        try a.submit(.remote(b.submit(.local(LocalEdit(operations: [Self.move("frmE1", into: "frmX1")]))).broadcast, from: Self.bo))
        let before = try Self.bytes(a.document)

        let redone = try a.submit(.redo)

        #expect(redone.kept.map(\.author) == [Self.bo])
        #expect(redone.applied.isEmpty)
        #expect(try Self.bytes(a.document) == before)
        #expect(!a.canRedo)
    }

    @Test("Bringing a deleted container back under its own orphan settles as the peers do")
    func reviveUnderItsOrphan() throws {
        let (a, b) = try Self.orphaned()
        let node = PenNode(id: "frmD1", common: PenNodeCommon(), kind: .frame(PenNode.FrameData(children: [])))

        try b.applyRemote(a.applyLocal(.insertNode(.init(node: node, parentID: "frmX1", pageID: nil))))

        #expect(a.parents == b.parents)
        #expect(try Self.bytes(a) == Self.bytes(b))
    }
}
