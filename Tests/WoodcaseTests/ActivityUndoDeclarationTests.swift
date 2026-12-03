//
//  ActivityUndoDeclarationTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// The inverse of an insert or a move into a container written without a `children` key
/// ends in a step that takes the list away again. Past a merge row, `undo` runs it as a
/// session's undo does, on the container as it stands, so what another writer wrote
/// there is kept and does not stop the walk.
@MainActor
struct ActivityUndoDeclarationTests {
    private static let json = Data(#"""
    {"version":"2.26","children":[
     {"type":"frame","id":"bare1","width":10,"height":10},
     {"type":"rectangle","id":"loose","width":2,"height":2},
     {"type":"rectangle","id":"other","width":3,"height":3}]}
    """#.utf8)

    private static let ana = Author(name: "ana", peerID: PeerID(rawValue: "ana"))

    private nonisolated static let insert = EditOperation.insertNode(EditOperation.InsertNode(
        node: PenNode(id: "kid01", common: PenNodeCommon(), kind: .rectangle(PenNode.RectangleData())),
        parentID: "bare1", pageID: nil
    ))

    private nonisolated static let move = EditOperation.moveNode(EditOperation.MoveNode(nodeID: "loose", newParentID: "bare1", pageID: nil))

    private nonisolated static let widen = EditOperation.setProperties(EditOperation.SetProperties(
        nodeID: "bare1", properties: ["kind.width": 77]
    ))

    private nonisolated static let rename = EditOperation.setProperties(EditOperation.SetProperties(
        nodeID: "other", properties: ["common.name": "theirs"]
    ))

    /// The file once ana's session has made `edit`, merged claude's `outside` write and
    /// saved, and ana has then run `undo`.
    private static func undone(
        _ edit: EditOperation, outside: EditOperation?
    ) async throws -> (before: EditableDocument, after: EditableDocument, result: ActivityUndo.Result) {
        let fixture = try SaveFixture()
        defer { fixture.remove() }
        let url = fixture.directory.appendingPathComponent("bare.pen")
        try PenParser.encodeForFile(PenParser.parse(json)).write(to: url)
        let session = try DocumentSession(document: PenParser.parse(contentsOf: url), author: ana, file: url, merger: .threeWay)
        if let outside {
            try await PenFileTransaction.run(at: url, identity: "claude", log: fixture.log) { _, recorder in
                try recorder.apply(outside)
            }
        }
        var unsaved = try [session.submit(.local(LocalEdit(operations: [edit])))]
        if outside != nil {
            guard case let .fileChanged(found, lineage) = try await PenFileTransaction.save(
                session.snapshot(), changes: unsaved, to: url, log: fixture.log
            ) else {
                throw EditingError.nodeNotFound(id: "the save was expected to find the file changed")
            }
            try unsaved.append(session.submit(.file(found, author: lineage.writer)))
        }
        let snapshot = session.snapshot()
        try await PenFileTransaction.save(snapshot, changes: unsaved, to: url, log: fixture.log)
        let before = try EditableDocument(from: PenParser.parse(contentsOf: url))
        let result = try await PenFileTransaction.run(at: url, identity: "ana", log: fixture.log) { document, recorder in
            try ActivityUndo.reverse(in: document, through: recorder, editing: url, log: fixture.log, identity: "ana")
        }.value
        return try (before, EditableDocument(from: PenParser.parse(contentsOf: url)), result)
    }

    @Test("Undo takes a node back out of a container another writer changed, keeping the change", arguments: [insert, move])
    func keepsAChangeToTheContainer(edit: EditOperation) async throws {
        let (_, after, result) = try await Self.undone(edit, outside: Self.widen)

        #expect(result.undone.count == 1)
        #expect(after.children["bare1"] == nil)
        #expect(after.nodes["kid01"] == nil)
        #expect(after.parents["loose"] == nil)
        guard case let .frame(frame)? = after.nodes["bare1"]?.kind else {
            Issue.record("bare1 is no frame")
            return
        }
        #expect(frame.width == .fixed(77))
    }

    @Test("Undo takes back a move into a bare container another writer added to, keeping their child")
    func keepsAnotherWritersChild() async throws {
        let theirs = EditOperation.insertNode(EditOperation.InsertNode(
            node: PenNode(id: "kid02", common: PenNodeCommon(), kind: .rectangle(PenNode.RectangleData())),
            parentID: "bare1", pageID: nil
        ))
        let (_, after, result) = try await Self.undone(Self.move, outside: theirs)

        #expect(result.undone.count == 1)
        #expect(after.children["bare1"] == ["kid02"])
        #expect(after.parents["loose"] == nil)
    }

    @Test("Undo takes back an insert or a move into a bare container nobody else touched", arguments: [insert, move])
    func undoesAnUntouchedContainer(edit: EditOperation) async throws {
        for outside in [nil, Self.rename] {
            let (_, after, result) = try await Self.undone(edit, outside: outside)

            #expect(result.undone.count == 1)
            #expect(result.stopped == nil)
            #expect(after.children["bare1"] == nil)
            #expect(after.nodes["kid01"] == nil)
            #expect(after.parents["loose"] == nil)
            #expect(after.nodes["other"]?.common.name == (outside == nil ? nil : "theirs"))
        }
    }
}
