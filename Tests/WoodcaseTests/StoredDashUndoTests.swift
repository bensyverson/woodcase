//
//  StoredDashUndoTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A write that moves a dash to a node's metadata undoes whole: the metadata it moved
/// the dash into goes back too, in a session, through the activity log and for a library
/// caller's own inverse, without taking back another author's later write to the dash.
@MainActor
struct StoredDashUndoTests {
    private static let ana = Author(name: "ana", peerID: PeerID(rawValue: "peer-ana"))
    private static let claude = Author(name: "claude", peerID: PeerID(rawValue: "peer-claude"))
    private static let dashPath = "common.metadata.woodcase.strokeDash"

    private static let json = ##"""
    {"version":"2.26","children":[
     {"type":"frame","id":"Cmp01","name":"Card","reusable":true,"width":100,"height":100,"stroke":"#000000","strokeWidth":2,"strokeDash":[8,4],
      "children":[{"type":"rectangle","id":"Rec01","name":"Box","width":50,"height":50}]},
     {"type":"ref","id":"Ref02","ref":"Cmp01"},
     {"type":"rectangle","id":"Plain","width":4,"height":4,"strokeDash":[1,2]}]}
    """##

    private static func source() throws -> PenDocument {
        try PenParser.parse(Data(json.utf8))
    }

    private static let retype = EditOperation.updateKind(.init(
        nodeID: "Plain", kind: .ref(.init(ref: "Cmp01", rootOverrides: ["strokeDash": .array([.int(3)])]))
    ))

    private static func dash(of id: String, in document: EditableDocument) -> AnyCodable? {
        document.nodes[id]?.common.metadata?[woodcase: .strokeDash]
    }

    private static func applying(
        _ operation: EditOperation, thenInverseTo id: String
    ) throws -> (before: PenNode, after: PenNode) {
        let document = try EditableDocument(from: source())
        let before = try #require(document.node(id: id))
        let inverse = try document.prepareInverse(of: operation)
        try document.apply(operation)
        for step in inverse {
            try document.apply(step)
        }
        return try (before, #require(document.node(id: id)))
    }

    @Test("The prepared inverse of a retype that moves a dash gives the node its own back")
    func preparedRetype() throws {
        let result = try Self.applying(Self.retype, thenInverseTo: "Plain")
        #expect(result.after == result.before)
    }

    @Test("The prepared inverse of a raw root-override dash on a ref with none leaves it with none")
    func preparedWriteOnAClearRef() throws {
        let result = try Self.applying(.setProperties(.init(
            nodeID: "Ref02", properties: ["kind.rootOverrides": .dictionary(["strokeDash": .array([.int(3)])])]
        )), thenInverseTo: "Ref02")
        #expect(result.after == result.before)
    }

    @Test("A session redoes a retype that moved a dash after undoing it")
    func sessionUndoAndRedo() throws {
        let session = try DocumentSession(document: Self.source(), author: Self.ana)
        let before = try #require(session.document.node(id: "Plain"))
        try session.submit(.local(LocalEdit(operations: [Self.retype])))
        let retyped = try #require(session.document.node(id: "Plain"))

        try session.submit(.undo)
        #expect(session.document.node(id: "Plain") == before)
        try session.submit(.redo)
        #expect(session.document.node(id: "Plain") == retyped)
    }

    @Test("Undoing a retype keeps another author's later dash and reports it")
    func laterForeignDashIsKept() throws {
        let original = try Self.source()
        let session = DocumentSession(document: original, author: Self.ana, collaborative: true)
        let peer = SessionTestPeer(Self.claude, document: original)
        try peer.receive(session.submit(.local(LocalEdit(operations: [Self.retype]))))
        let theirs = AnyCodable.array([.int(7)])
        try session.submit(.remote(
            peer.edit(.overrideRoot(.init(refNodeID: "Plain", properties: ["strokeDash": theirs]))),
            from: Self.claude
        ))

        let change = try session.submit(.undo)

        #expect(Self.dash(of: "Plain", in: session.document) == theirs)
        #expect(change.kept.contains(KeptChange(key: .property(node: "Plain", path: Self.dashPath), author: Self.claude)))
    }

    @Test("undo through the activity log gives a retyped node its own dash back")
    func activityLogUndo() async throws {
        let fixture = try SaveFixture()
        defer { fixture.remove() }
        let url = fixture.directory.appendingPathComponent("dash.pen")
        try PenParser.encodeForFile(Self.source()).write(to: url)
        let written = try Data(contentsOf: url)
        try await PenFileTransaction.run(at: url, identity: "ana", log: fixture.log) { _, recorder in
            try recorder.apply(Self.retype)
        }

        try await PenFileTransaction.run(at: url, identity: "ana", log: fixture.log) { document, recorder in
            _ = try ActivityUndo.reverse(in: document, through: recorder, editing: url, log: fixture.log, identity: "ana")
        }

        #expect(try Data(contentsOf: url) == written)
    }
}
