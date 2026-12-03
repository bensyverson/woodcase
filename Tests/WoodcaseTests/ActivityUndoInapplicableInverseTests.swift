//
//  ActivityUndoInapplicableInverseTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Past a merge row a row is judged without the folded-in work, but its inverse runs on
/// the document that holds it. An inverse that no longer applies there stops the walk as
/// a stale row does, keeping the steps above it, rather than failing the whole `undo`.
@MainActor
struct ActivityUndoInapplicableInverseTests {
    private static let json = Data(#"""
    {"version":"2.26","children":[
     {"type":"rectangle","id":"other","width":3,"height":3},
     {"type":"frame","id":"boxA1","width":10,"height":10,"children":[
       {"type":"rectangle","id":"s1","width":1,"height":1},
       {"type":"rectangle","id":"s2","width":1,"height":1},
       {"type":"rectangle","id":"s3","width":1,"height":1}]},
     {"type":"frame","id":"boxB1","width":10,"height":10,"children":[]}]}
    """#.utf8)

    private static let ana = Author(name: "ana", peerID: PeerID(rawValue: "ana"))

    /// What claude writes to the file while ana's edit is unsaved.
    enum Outside: String, CaseIterable {
        /// Deletes the siblings above ana's, so her old index is past the end.
        case siblingsDeleted
        /// Deletes the container ana's node came from.
        case containerDeleted
        /// Empties that container and retypes it to a node that holds no children.
        case containerRetyped

        var operations: [EditOperation] {
            func delete(_ id: String) -> EditOperation {
                .deleteNode(EditOperation.DeleteNode(nodeID: id))
            }
            let retype = EditOperation.updateKind(EditOperation.UpdateKind(
                nodeID: "boxA1", kind: .rectangle(PenNode.RectangleData())
            ))
            return switch self {
            case .siblingsDeleted: [delete("s1"), delete("s2")]
            case .containerDeleted: [delete("boxA1")]
            case .containerRetyped: [delete("s1"), delete("s2"), delete("s3"), retype]
            }
        }

        /// Ana's edit that the outside write leaves no way to take back.
        var edit: EditOperation {
            switch self {
            case .siblingsDeleted: .deleteNode(EditOperation.DeleteNode(nodeID: "s3"))
            case .containerDeleted, .containerRetyped:
                .moveNode(EditOperation.MoveNode(nodeID: "s3", newParentID: "boxB1", pageID: nil))
            }
        }
    }

    @Test(
        "A row whose inverse no longer applies is refused as stale, and the steps above it are kept",
        arguments: Outside.allCases
    )
    func stopsAtAnInapplicableInverse(outside: Outside) async throws {
        let fixture = try SaveFixture()
        defer { fixture.remove() }
        let url = fixture.directory.appendingPathComponent("stale.pen")
        try PenParser.encodeForFile(PenParser.parse(Self.json)).write(to: url)
        let session = try DocumentSession(
            document: PenParser.parse(contentsOf: url), author: Self.ana, file: url, merger: .threeWay
        )
        try await PenFileTransaction.run(at: url, identity: "claude", log: fixture.log) { _, recorder in
            for operation in outside.operations {
                try recorder.apply(operation)
            }
        }
        let rename = EditOperation.setProperties(EditOperation.SetProperties(
            nodeID: "other", properties: ["common.name": "mine"]
        ))
        var unsaved = try [outside.edit, rename].map { try session.submit(.local(LocalEdit(operations: [$0]))) }
        guard case let .fileChanged(found, lineage) = try await PenFileTransaction.save(
            session.snapshot(), changes: unsaved, to: url, log: fixture.log
        ) else {
            Issue.record("the save was expected to find the file changed")
            return
        }
        try unsaved.append(session.submit(.file(found, author: lineage.writer)))
        try await PenFileTransaction.save(session.snapshot(), changes: unsaved, to: url, log: fixture.log)
        let saved = try EditableDocument(from: PenParser.parse(contentsOf: url))

        let result = try await PenFileTransaction.run(at: url, identity: "ana", log: fixture.log) { document, recorder in
            try ActivityUndo.reverse(
                in: document, through: recorder, editing: url, log: fixture.log, identity: "ana", limit: 2
            )
        }.value

        let after = try EditableDocument(from: PenParser.parse(contentsOf: url))
        #expect(result.undone.map(\.nodes.first) == ["other"])
        guard case .blockedByStale? = result.stopped else {
            Issue.record("expected a stale stop, got \(String(describing: result.stopped))")
            return
        }
        #expect(after.nodes["other"]?.common.name == nil)
        #expect(after.nodes["s3"] == saved.nodes["s3"])
        #expect(after.children["boxA1"] == saved.children["boxA1"])
        #expect(after.children["boxB1"] == saved.children["boxB1"])
    }
}
