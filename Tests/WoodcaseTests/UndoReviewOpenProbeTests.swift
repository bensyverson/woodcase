//
//  UndoReviewOpenProbeTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Red probes for what a review of `undo` past a merge row, the merge's sibling moves
/// and the replication of the stored form found and left open. Each is disabled until
/// its fix lands.
@MainActor
struct UndoReviewOpenProbeTests {
    private static let ana = Author(name: "ana", peerID: PeerID(rawValue: "ana"))

    @Test(
        "An insert or a move on a freshly seeded replica reaches a peer in place",
        .disabled("ktOTEg: a seeded replica's clock does not start past the seeded list positions"),
        arguments: ["insert", "move"]
    )
    func freshReplicaPlacement(edit: String) throws {
        let boards = (0 ... 6).map { #"{"type":"rectangle","id":"r\#($0)"}"# }.joined(separator: ",")
        let source = try PenParser.parse(Data(#"{"version":"2.26","children":[\#(boards)]}"#.utf8))
        let a = EditableDocument(from: source, peerID: PeerID(rawValue: "peerA"))
        let b = EditableDocument(from: source, peerID: PeerID(rawValue: "peerB"))
        let operation: EditOperation = edit == "insert"
            ? .insertNode(.init(
                node: PenNode(id: "new", common: PenNodeCommon(), kind: .rectangle(PenNode.RectangleData())),
                parentID: nil, index: 5, pageID: nil
            ))
            : .moveNode(.init(nodeID: "r1", newParentID: nil, index: 4, pageID: nil))

        try b.applyRemote(a.applyLocal(operation))

        #expect(a.pages.first?.rootIDs == b.pages.first?.rootIDs)
    }

    @Test(
        "Undoing a whole-metadata write of a null dash leaves a ref that had no dash without one",
        .disabled("wZgdUe: the session's inverse is taken from the written metadata, not the stored form")
    )
    func nullDashOnAClearRef() throws {
        let source = try PenParser.parse(Data(##"""
        {"version":"2.26","children":[
         {"type":"frame","id":"Cmp01","reusable":true,"strokeDash":[8,4],"children":[]},
         {"type":"ref","id":"Ref02","ref":"Cmp01"}]}
        """##.utf8))
        let session = DocumentSession(document: source, author: Self.ana)
        let before = try #require(session.document.node(id: "Ref02"))
        var common = before.common
        var metadata = PenMetadata(type: "woodcase")
        metadata[woodcase: .strokeDash] = .null
        common.metadata = metadata
        try session.submit(.local(LocalEdit(operations: [.updateCommon(.init(nodeID: "Ref02", common: common))])))

        try session.submit(.undo)

        #expect(session.document.node(id: "Ref02") == before)
    }

    /// The file once ana's session has made `edit`, merged claude's `outside` write and
    /// saved, and ana has then run `undo`.
    private static func undone(
        _ json: String, _ edit: EditOperation, outside: EditOperation
    ) async throws -> (after: EditableDocument, result: ActivityUndo.Result) {
        let fixture = try SaveFixture()
        defer { fixture.remove() }
        let url = fixture.directory.appendingPathComponent("open.pen")
        try PenParser.encodeForFile(PenParser.parse(Data(json.utf8))).write(to: url)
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

    private static let list = #"""
    {"version":"2.26","children":[{"type":"frame","id":"boxA1","width":10,"height":10,"children":[
     {"type":"rectangle","id":"s1","width":1,"height":1},
     {"type":"rectangle","id":"s2","width":1,"height":1},
     {"type":"rectangle","id":"s3","width":1,"height":1},
     {"type":"rectangle","id":"s4","width":1,"height":1}]}]}
    """#

    @Test(
        "A node goes back before its old next sibling when the one it sat after is gone",
        .disabled("QzOZb2: with its anchor gone a placement falls back to the old index")
    )
    func anchorDeleted() async throws {
        let (after, result) = try await Self.undone(
            Self.list, .deleteNode(.init(nodeID: "s3")), outside: .deleteNode(.init(nodeID: "s2"))
        )

        #expect(result.undone.count == 1)
        #expect(after.children["boxA1"] == ["s1", "s3", "s4"])
    }

    private static let pages = #"""
    {"version":"2.26","children":[
     {"type":"page","id":"one","name":"One","children":[{"type":"rectangle","id":"r1","width":1,"height":1}]},
     {"type":"page","id":"two","name":"Two","children":[{"type":"rectangle","id":"r2","width":1,"height":1}]}]}
    """#

    @Test(
        "Another writer's edit on a page leaves ana's reorder of that page undoable",
        .disabled("xr22UA: a page row counts every node on the page as its subject")
    )
    func pageReorder() async throws {
        let (after, result) = try await Self.undone(
            Self.pages, .movePage(.init(pageID: "two", index: 0)),
            outside: .setProperties(.init(nodeID: "r2", properties: ["common.name": "theirs"]))
        )

        #expect(result.undone.count == 1)
        #expect(after.pages.map(\.id) == ["one", "two"])
    }

    private static let boards = #"""
    {"version":"2.26","children":[
     {"type":"frame","id":"boxA1","width":10,"height":10,"children":[{"type":"rectangle","id":"s1","width":1,"height":1}]},
     {"type":"frame","id":"boxB1","width":10,"height":10,"children":[]},
     {"type":"rectangle","id":"loose","width":1,"height":1}]}
    """#

    @Test(
        "Another writer reordering boards leaves ana's move of a node out to the end undoable",
        .disabled("sDVmje: the merge moves ana's node along with the board it follows, so it counts as theirs")
    )
    func followsAMovedBoard() async throws {
        let (after, result) = try await Self.undone(
            Self.boards, .moveNode(.init(nodeID: "s1", index: 3, pageID: nil)),
            outside: .moveNode(.init(nodeID: "loose", index: 0, pageID: nil))
        )

        #expect(result.undone.count == 1)
        #expect(after.children["boxA1"] == ["s1"])
    }
}
