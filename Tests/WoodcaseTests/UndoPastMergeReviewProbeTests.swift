//
//  UndoPastMergeReviewProbeTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Red probes for what a review of `undo` past a merge row found and left open: steps it
/// refuses although the other writer changed nothing they write. Each is disabled until
/// its fix lands.
@MainActor
struct UndoPastMergeReviewProbeTests {
    private static let json = Data(#"""
    {"version":"2.26","children":[
     {"type":"rectangle","id":"first","width":1,"height":1},
     {"type":"rectangle","id":"later","width":2,"height":2},
     {"type":"frame","id":"bare1","width":10,"height":10},
     {"type":"frame","id":"boxA1","width":10,"height":10,"children":[
       {"type":"rectangle","id":"s1","width":1,"height":1},
       {"type":"rectangle","id":"s2","width":1,"height":1}]}]}
    """#.utf8)

    private static let ana = Author(name: "ana", peerID: PeerID(rawValue: "ana"))

    /// The file once ana's session has made `edit`, merged claude's `outside` write and
    /// saved, and ana has then run `undo`.
    private static func undone(
        _ edit: EditOperation, outside: EditOperation
    ) async throws -> (after: EditableDocument, result: ActivityUndo.Result) {
        let fixture = try SaveFixture()
        defer { fixture.remove() }
        let url = fixture.directory.appendingPathComponent("probe.pen")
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

    @Test(
        "Another writer deleting a board leaves ana's rename of a later board undoable",
        .disabled("U60oqH: the merge's sibling moves count every later board as touched")
    )
    func renameAfterABoardIsDeleted() async throws {
        let (after, result) = try await Self.undone(
            .setProperties(.init(nodeID: "later", properties: ["common.name": "mine"])),
            outside: .deleteNode(.init(nodeID: "first"))
        )
        #expect(result.undone.count == 1)
        #expect(after.nodes["later"]?.common.name == nil)
    }

    @Test(
        "Another writer's child in a bare container leaves ana's own insert there undoable",
        .disabled("cC9VV1: the declaration step names the container, so the whole row is refused")
    )
    func insertBesideAnotherWritersChild() async throws {
        func insert(_ id: String) -> EditOperation {
            .insertNode(.init(
                node: PenNode(id: id, common: PenNodeCommon(), kind: .rectangle(PenNode.RectangleData())),
                parentID: "bare1", pageID: nil
            ))
        }
        let (after, result) = try await Self.undone(insert("mine1"), outside: insert("theirs"))
        #expect(result.undone.count == 1)
        #expect(after.children["bare1"] == ["theirs"])
    }

    @Test(
        "Another writer deleting a sibling leaves ana's delete of the last child undoable",
        .disabled("zbBbCD: a logged inverse carries an index and no anchor, so the row is refused")
    )
    func deleteOfTheLastChild() async throws {
        let (after, result) = try await Self.undone(
            .deleteNode(.init(nodeID: "s2")), outside: .deleteNode(.init(nodeID: "s1"))
        )
        #expect(result.undone.count == 1)
        #expect(after.children["boxA1"] == ["s2"])
    }
}
