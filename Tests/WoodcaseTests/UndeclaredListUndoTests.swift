//
//  UndeclaredListUndoTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A node put into a frame or group written without a `children` key, then taken back,
/// leaves no `"children": []` behind.
@MainActor
struct UndeclaredListUndoTests {
    private static let json = Data(#"""
    {"version":"2.26","children":[
     {"type":"frame","id":"bare1","width":10,"height":10},
     {"type":"rectangle","id":"loose","width":2,"height":2}]}
    """#.utf8)

    private static let ana = Author(name: "ana", peerID: PeerID(rawValue: "ana"))

    private nonisolated static let insert = EditOperation.insertNode(EditOperation.InsertNode(
        node: PenNode(id: "kid01", common: PenNodeCommon(), kind: .rectangle(PenNode.RectangleData())),
        parentID: "bare1", pageID: nil
    ))

    private nonisolated static let move = EditOperation.moveNode(EditOperation.MoveNode(nodeID: "loose", newParentID: "bare1", pageID: nil))

    private static func session(collaborative: Bool = false) throws -> DocumentSession {
        try DocumentSession(document: PenParser.parse(json), author: ana, collaborative: collaborative)
    }

    @Test("Undo restores the bytes, redo the edit, and undo the bytes again", arguments: [insert, move], [false, true])
    func undoRedoUndo(operation: EditOperation, collaborative: Bool) throws {
        let session = try Self.session(collaborative: collaborative)
        let original = try PageProofFixture.bytes(session.document)
        try session.submit(.local(LocalEdit(operations: [operation])))
        let edited = try PageProofFixture.bytes(session.document)

        try session.submit(.undo)
        #expect(try PageProofFixture.bytes(session.document) == original)
        try session.submit(.redo)
        #expect(try PageProofFixture.bytes(session.document) == edited)
        try session.submit(.undo)
        #expect(try PageProofFixture.bytes(session.document) == original)
    }

    @Test("The prepared inverse restores the bytes", arguments: [insert, move])
    func preparedInverse(operation: EditOperation) throws {
        let document = try EditableDocument(from: PenParser.parse(Self.json))
        let original = try PageProofFixture.bytes(document)
        let inverse = try document.prepareInverse(of: operation)
        try document.apply(operation)

        for step in inverse {
            try document.apply(step)
        }

        #expect(try PageProofFixture.bytes(document) == original)
    }

    /// Undoes an insert after another author's merge has written `edit` on the container.
    private static func undone(after edit: EditOperation) throws -> DocumentSession {
        let session = try session()
        try session.submit(.local(LocalEdit(operations: [insert])))
        var theirs = PendingChange(logsActivity: false)
        try session.apply(edit, into: &theirs)
        session.ledger.stamp(theirs.keys, by: Author(name: "bo", peerID: PeerID(rawValue: "bo")), at: 99)

        let change = try session.submit(.undo)

        #expect(change.kept.isEmpty && change.unrestored.isEmpty)
        #expect(session.document.nodes["kid01"] == nil)
        return session
    }

    @Test("Undo restores the missing list and keeps what another author wrote on the container")
    func undoKeepsAnotherAuthorsWrite() throws {
        let session = try Self.undone(after: .setProperties(EditOperation.SetProperties(
            nodeID: "bare1", properties: ["kind.width": 77]
        )))

        #expect(session.document.children["bare1"] == nil)
        guard case let .frame(frame)? = session.document.nodes["bare1"]?.kind else {
            Issue.record("bare1 is no frame")
            return
        }
        #expect(frame.width == .fixed(77))
    }

    @Test("Undo keeps a node another author put into the container")
    func undoKeepsAnotherAuthorsChild() throws {
        let session = try Self.undone(after: .insertNode(EditOperation.InsertNode(
            node: PenNode(id: "kid02", common: PenNodeCommon(), kind: .rectangle(PenNode.RectangleData())),
            parentID: "bare1", pageID: nil
        )))

        #expect(session.document.children["bare1"] == ["kid02"])
    }

    @Test("Undo still runs once another author has deleted the container the node has left")
    func undoAfterTheContainerIsGone() throws {
        let session = try Self.session()
        try session.submit(.local(LocalEdit(operations: [Self.insert])))
        try session.submit(.local(LocalEdit(operations: [
            .moveNode(EditOperation.MoveNode(nodeID: "kid01", newParentID: nil, pageID: nil)),
        ])))
        var theirs = PendingChange(logsActivity: false)
        try session.apply(.deleteNode(EditOperation.DeleteNode(nodeID: "bare1")), into: &theirs)
        session.ledger.stamp(theirs.keys, by: Author(name: "bo", peerID: PeerID(rawValue: "bo")), at: 99)
        // The move back is bo's to keep; the insert below it can still be taken back.
        try session.submit(.undo)

        try session.submit(.undo)

        #expect(session.document.nodes["kid01"] == nil)
        #expect(!session.canUndo)
    }
}
