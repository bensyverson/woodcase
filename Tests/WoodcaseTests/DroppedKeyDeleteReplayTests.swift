//
//  DroppedKeyDeleteReplayTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A detaching delete leaves an instance under a dropped spelling in the file, so every
/// later path that repeats or finishes that delete has to get past it too.
struct DroppedKeyDeleteReplayTests {
    private static let json = """
    {"version": "2.21", "children": [
      {"id": "Kay", "name": "Kay", "type": "frame", "reusable": true, "width": 20, "height": 20},
      {"id": "Box", "name": "Box", "type": "frame", "reusable": true, "width": 80, "height": 30, "children": [
        {"id": "Hole", "name": "Hole", "type": "frame", "slot": [], "width": 80, "height": 30}]},
      {"id": "Outer", "name": "Outer", "type": "frame", "reusable": true, "width": 80, "height": 30, "children": [
        {"id": "Mid", "name": "Mid", "type": "ref", "ref": "Box"}]},
      {"id": "Use", "name": "Use", "type": "ref", "ref": "Outer", "descendants":
        {"Mid/Nope/Hole": {"children": [{"id": "Kin", "type": "ref", "ref": "Kay"}]}}},
      {"id": "Other", "name": "Other", "type": "ref", "ref": "Kay"}
    ]}
    """

    private let author = Author(name: "ana", peerID: PeerID(rawValue: "peer-ana"))

    private func parsed() throws -> PenDocument {
        try PenParser.parse(Data(Self.json.utf8))
    }

    private func removal(in document: EditableDocument) throws -> [EditOperation] {
        try BatchApplier.plan(
            .rm(BatchOperation.RemoveOp(target: #require(NodeAddress("Kay")), detach: true)),
            in: document, tags: [:]
        ).operations
    }

    @Test(
        "A collaborative detaching delete beside a dropped fill lands whole",
        .disabled("Issue 03EICo: refuses after detaching the stored instance")
    )
    func collaborativeDirectDelete() throws {
        let doc = try EditableDocument(from: parsed(), peerID: author.peerID)

        _ = try doc.applyLocal(.deleteNode(.init(nodeID: "Kay", instances: .detach)))

        #expect(doc.nodes["Kay"] == nil)
    }

    @Test(
        "A merge folds in a detaching delete made beside a dropped fill",
        .disabled("Issue TnQVl2: the replayed delete refuses")
    )
    func mergeReplay() throws {
        let base = try EditableDocument(from: parsed())
        let ours = try EditableDocument(from: parsed())
        let theirs = try EditableDocument(from: parsed())
        for operation in try removal(in: theirs) {
            try theirs.apply(operation)
        }

        for operation in DocumentMerge.merge(base: base, ours: ours, theirs: theirs).operations {
            try ours.apply(operation)
        }

        #expect(ours.nodes["Kay"] == nil)
    }

    @Test(
        "Redo repeats a detaching delete made beside a dropped fill",
        .disabled("Issue TnQVl2: redo's delete refuses"),
        arguments: [false, true]
    )
    func redo(collaborative: Bool) throws {
        let session = try DocumentSession(document: parsed(), author: author, collaborative: collaborative)
        _ = try session.submit(.local(LocalEdit(operations: removal(in: session.document))))
        _ = try session.submit(.undo)

        _ = try session.submit(.redo)

        #expect(session.document.nodes["Kay"] == nil)
    }
}
