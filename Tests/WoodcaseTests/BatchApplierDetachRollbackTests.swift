//
//  BatchApplierDetachRollbackTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A batch line that fails after it has detached an instance rolls back through the
/// inverses captured before each edit, so those inverses have to undo the detach
/// completely — the expanded subtree out, the ref back in.
@MainActor
struct BatchApplierDetachRollbackTests {
    /// A component holding a nested component, an instance of the outer one, and an
    /// instance of the inner one outside both.
    private func document() throws -> EditableDocument {
        try EditableDocument(from: PenParser.parse(#"""
        {"version": "2.17", "children": [
          {"id": "Outer", "name": "Outer", "type": "frame", "reusable": true, "children": [
            {"id": "Inner", "name": "Inner", "type": "frame", "reusable": true, "children": [
              {"id": "Lbl", "name": "Label", "type": "text", "content": "hi"}
            ]}
          ]},
          {"id": "Board", "name": "Board", "type": "frame", "children": [
            {"id": "OutI", "name": "OuterUse", "type": "ref", "ref": "Outer"},
            {"id": "InnI", "name": "InnerUse", "type": "ref", "ref": "Inner"}
          ]}
        ]}
        """#))
    }

    @Test("An edit that fails after a detach leaves the document exactly as it was")
    func failedLineRollsBackTheDetach() throws {
        let editable = try document()
        let before = editable.materialize()
        // The delete that follows the detach does not detach, so the inner component's
        // instance refuses it, after the detach has already run.
        let line = BatchPlan(operations: [
            .detachRef(EditOperation.DetachRef(refNodeID: "OutI")),
            .deleteNode(EditOperation.DeleteNode(nodeID: "Outer")),
        ])
        let session = BatchApplier.writingSession(editing: editable, recorder: nil)
        let checkpoint = session.checkpoint()
        var undo: [[EditOperation]] = []
        var outcome = BatchApplier.LineOutcome()

        #expect(throws: (any Error).self) {
            try BatchApplier.apply(line, to: session, batchStart: session.document.documentRevision, undo: &undo, into: &outcome)
        }
        try session.rollback(to: checkpoint)

        #expect(editable.materialize() == before)
    }

    @Test("A detaching delete detaches the instances of what the target holds too")
    func detachesNested() throws {
        let editable = try document()

        let report = try BatchApplier.apply(
            BatchOperation.decodeJSONL(#"{"op":"rm","target":"Outer","detach":true}"#), to: editable
        )

        #expect(report.lines.map(\.status) == [.applied])
        #expect(editable.node(id: "Outer") == nil)
        #expect(editable.instanceIDs(ofComponent: "Inner").isEmpty)
    }
}
