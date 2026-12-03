//
//  ActivityUndoMergeGuardTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// What `undo` past a merge row makes of the guards on authored writes. Taking the
/// folded-in work out of a scratch copy returns it to a state the document held, which
/// no guard may refuse. A step the real document would refuse stops the walk, keeping
/// the steps above it.
@MainActor
struct ActivityUndoMergeGuardTests {
    private static let ana = Author(name: "ana", peerID: PeerID(rawValue: "ana"))

    private static func set(_ nodeID: String, _ properties: [String: AnyCodable]) -> EditOperation {
        .setProperties(EditOperation.SetProperties(nodeID: nodeID, properties: properties))
    }

    /// The file once ana's session has made `edits`, merged claude's `outside` write and
    /// saved, and ana has then run `undo` for `limit` steps.
    private static func undone(
        _ json: String, edits: [EditOperation], outside: EditOperation, limit: Int = 1
    ) async throws -> (after: EditableDocument, result: ActivityUndo.Result) {
        let fixture = try SaveFixture()
        defer { fixture.remove() }
        let url = fixture.directory.appendingPathComponent("guard.pen")
        try PenParser.encodeForFile(PenParser.parse(Data(json.utf8))).write(to: url)
        let session = try DocumentSession(document: PenParser.parse(contentsOf: url), author: ana, file: url, merger: .threeWay)
        try await PenFileTransaction.run(at: url, identity: "claude", log: fixture.log) { _, recorder in
            try recorder.apply(outside)
        }
        var unsaved = try edits.map { try session.submit(.local(LocalEdit(operations: [$0]))) }
        guard case let .fileChanged(found, lineage) = try await PenFileTransaction.save(
            session.snapshot(), changes: unsaved, to: url, log: fixture.log
        ) else {
            throw EditingError.nodeNotFound(id: "the save was expected to find the file changed")
        }
        try unsaved.append(session.submit(.file(found, author: lineage.writer)))
        try await PenFileTransaction.save(session.snapshot(), changes: unsaved, to: url, log: fixture.log)
        let result = try await PenFileTransaction.run(at: url, identity: "ana", log: fixture.log) { document, recorder in
            try ActivityUndo.reverse(
                in: document, through: recorder, editing: url, log: fixture.log, identity: "ana", limit: limit
            )
        }.value
        return try (EditableDocument(from: PenParser.parse(contentsOf: url)), result)
    }

    /// A file holding something an author may not write, and the write that takes it out.
    enum Held: CaseIterable {
        case reusableNote, componentLoop

        var json: String {
            let nodes = switch self {
            case .reusableNote: #"{"type":"note","id":"nt001","reusable":true}"#
            case .componentLoop:
                #"{"type":"frame","id":"CmpA1","reusable":true,"children":[{"type":"ref","id":"rA001","ref":"CmpB1"}]},"#
                    + #"{"type":"frame","id":"CmpB1","reusable":true,"children":[{"type":"ref","id":"rB001","ref":"CmpA1"}]}"#
            }
            return #"{"version":"2.26","children":[\#(nodes),{"type":"rectangle","id":"other","width":1,"height":1}]}"#
        }

        var repair: EditOperation {
            switch self {
            case .reusableNote:
                .setProperties(EditOperation.SetProperties(nodeID: "nt001", properties: ["common.reusable": .bool(false)]))
            case .componentLoop: .deleteNode(EditOperation.DeleteNode(nodeID: "rB001"))
            }
        }
    }

    @Test("Another writer repairing what no author may write leaves ana's other edit undoable", arguments: Held.allCases)
    func repairByAnotherWriter(held: Held) async throws {
        let (after, result) = try await Self.undone(
            held.json, edits: [Self.set("other", ["common.name": "mine"])], outside: held.repair
        )

        #expect(result.undone.count == 1)
        #expect(after.nodes["other"]?.common.name == nil)
    }

    @Test("A step into a node another writer has since locked stops the walk, keeping the steps above it")
    func lockedByAnotherWriter() async throws {
        let json = #"""
        {"version":"2.26","children":[
         {"type":"frame","id":"box01","width":9,"height":9,"children":[{"type":"rectangle","id":"kid01","width":1,"height":1}]},
         {"type":"rectangle","id":"other","width":1,"height":1}]}
        """#
        let (after, result) = try await Self.undone(
            json,
            edits: [Self.set("kid01", ["kind.width": 4]), Self.set("other", ["common.name": "mine"])],
            outside: Self.set("box01", ["common.metadata.woodcase.locked": .bool(true)]),
            limit: 2
        )

        #expect(result.undone.map(\.nodes.first) == ["other"])
        guard case .blockedByStale? = result.stopped else {
            Issue.record("expected a stale stop, got \(String(describing: result.stopped))")
            return
        }
        #expect(after.nodes["other"]?.common.name == nil)
        let kid = try #require(after.node(id: "kid01"))
        #expect(try NodePropertyCodec.value(at: "kind.width", of: kid) == 4)
    }
}
