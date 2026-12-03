//
//  ActivityUndoAnchorTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Past a merge row, `undo` puts a node back beside the sibling it sat after, as a
/// session's undo does, since the work the merge folded in may have added or removed
/// siblings above the old position.
@MainActor
struct ActivityUndoAnchorTests {
    private static let json = Data(#"""
    {"version":"2.26","children":[
     {"type":"rectangle","id":"first","width":1,"height":1},
     {"type":"rectangle","id":"later","width":2,"height":2},
     {"type":"frame","id":"boxB1","width":10,"height":10,"children":[]},
     {"type":"frame","id":"boxA1","width":10,"height":10,"children":[
       {"type":"rectangle","id":"s1","width":1,"height":1},
       {"type":"rectangle","id":"s2","width":1,"height":1},
       {"type":"rectangle","id":"s3","width":1,"height":1}]}]}
    """#.utf8)

    private static let ana = Author(name: "ana", peerID: PeerID(rawValue: "ana"))

    /// The file once ana's session has made `edit`, merged claude's `outside` write and
    /// saved, and ana has then run `undo`.
    private static func undone(
        _ edit: EditOperation, outside: EditOperation
    ) async throws -> (after: EditableDocument, result: ActivityUndo.Result) {
        let fixture = try SaveFixture()
        defer { fixture.remove() }
        let url = fixture.directory.appendingPathComponent("anchor.pen")
        try PenParser.encodeForFile(PenParser.parse(json)).write(to: url)
        let session = try DocumentSession(document: PenParser.parse(contentsOf: url), author: ana, file: url, merger: .threeWay)
        try await PenFileTransaction.run(at: url, identity: "claude", log: fixture.log) { _, recorder in
            try recorder.apply(outside)
        }
        var unsaved = try [session.submit(.local(LocalEdit(operations: [edit])))]
        guard case let .fileChanged(found, lineage) = try await PenFileTransaction.save(
            session.snapshot(), changes: unsaved, to: url, log: fixture.log
        ) else {
            throw EditingError.nodeNotFound(id: "the save was expected to find the file changed")
        }
        try unsaved.append(session.submit(.file(found, author: lineage.writer)))
        try await PenFileTransaction.save(session.snapshot(), changes: unsaved, to: url, log: fixture.log)
        let result = try await PenFileTransaction.run(at: url, identity: "ana", log: fixture.log) { document, recorder in
            try ActivityUndo.reverse(in: document, through: recorder, editing: url, log: fixture.log, identity: "ana")
        }.value
        return try (EditableDocument(from: PenParser.parse(contentsOf: url)), result)
    }

    private static func rectangle(_ id: String) -> PenNode {
        PenNode(id: id, common: PenNodeCommon(), kind: .rectangle(PenNode.RectangleData()))
    }

    /// Ana's edit taking `s2` from between `s1` and `s3`.
    enum Removal: CaseIterable {
        case deleted, movedOut

        var operation: EditOperation {
            switch self {
            case .deleted: .deleteNode(EditOperation.DeleteNode(nodeID: "s2"))
            case .movedOut: .moveNode(EditOperation.MoveNode(nodeID: "s2", newParentID: "boxB1", pageID: nil))
            }
        }
    }

    @Test("A node goes back after its old neighbor when another writer added a sibling above", arguments: Removal.allCases)
    func besideItsNeighbor(removal: Removal) async throws {
        let (after, result) = try await Self.undone(removal.operation, outside: .insertNode(.init(
            node: Self.rectangle("theirs"), parentID: "boxA1", index: 0, pageID: nil
        )))

        #expect(result.undone.count == 1)
        #expect(after.children["boxA1"] == ["theirs", "s1", "s2", "s3"])
    }

    @Test("A board goes back after its old neighbor when another writer added one above")
    func boardBesideItsNeighbor() async throws {
        let (after, result) = try await Self.undone(
            .deleteNode(.init(nodeID: "later")),
            outside: .insertNode(.init(node: Self.rectangle("theirs"), parentID: nil, index: 0, pageID: nil))
        )

        #expect(result.undone.count == 1)
        #expect(after.pages.first?.rootIDs == ["theirs", "first", "later", "boxB1", "boxA1"])
    }
}
