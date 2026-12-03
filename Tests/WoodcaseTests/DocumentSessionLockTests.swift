//
//  DocumentSessionLockTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// The session holds every local edit to the lock rule, however it was built (leaf
/// `1J3Zbr`): an edit of raw ``EditOperation``s that never met a planner is refused as
/// a planned one is, while undo, redo, a file merge and a collaborator's operations apply
/// as they stand, so replicas converge. The fixture is `Fixtures/locked.pen`
/// (``LockFixture``): `Board/Card` is locked and holds `Title`.
struct DocumentSessionLockTests {
    private let ana = Author(name: "ana", peerID: PeerID(rawValue: "peer-ana"))
    private let claude = Author(name: "claude", peerID: PeerID(rawValue: "peer-claude"))

    private func makeSession(collaborative: Bool = false) throws -> DocumentSession {
        try DocumentSession(
            document: LockFixture.document().materialize(),
            author: ana,
            collaborative: collaborative,
            merger: ThreeWayMerger()
        )
    }

    private func set(_ nodeID: String, _ properties: [String: AnyCodable]) -> EditOperation {
        .setProperties(EditOperation.SetProperties(nodeID: nodeID, properties: properties))
    }

    /// The refusal a local edit of `operations` throws, or `nil` when it commits.
    private func refusal(_ operations: [EditOperation], in session: DocumentSession) -> EditRefusal? {
        do {
            try session.submit(.local(LocalEdit(operations: operations)))
            return nil
        } catch let refusal as EditRefusal {
            return refusal
        } catch {
            Issue.record("expected an EditRefusal, got \(error)")
            return nil
        }
    }

    // MARK: - Local edits are refused

    @Test("A raw local write to a locked node is refused with nodeLocked, and changes nothing")
    func rawWriteToLockedNodeIsRefused() throws {
        let session = try makeSession()
        let before = session.document.materialize()

        let refused = refusal([set("Crd01", ["common.opacity": 0.5])], in: session)

        #expect(refused?.code == .nodeLocked)
        #expect(refused?.detail == .nodeLocked(nodeID: "Crd01", lockedNodeID: "Crd01", relation: .isLocked))
        #expect(refused?.suggestion?.contains("common.locked=false") == true)
        #expect(session.document.materialize() == before)
        #expect(session.sequence == 0)
        #expect(!session.canUndo)
    }

    @Test("A raw local write inside a locked node is refused, naming the locked node")
    func rawWriteInsideLockedNodeIsRefused() throws {
        let session = try makeSession()

        let refused = refusal([set("Ttl01", ["kind.width": 80])], in: session)

        #expect(refused?.detail == .nodeLocked(nodeID: "Ttl01", lockedNodeID: "Crd01", relation: .insideLocked))
    }

    @Test("Raw structural edits a lock covers are refused: an insert into it, a move out of it, a delete of its holder")
    func rawStructuralEditsAreRefused() throws {
        let session = try makeSession()
        let rectangle = PenNode(
            id: "New01", common: PenNodeCommon(name: "New"),
            kind: .rectangle(PenNode.RectangleData(width: .fixed(4), height: .fixed(4)))
        )

        let insert = refusal([.insertNode(EditOperation.InsertNode(node: rectangle, parentID: "Crd01", pageID: nil))], in: session)
        let move = refusal([.moveNode(EditOperation.MoveNode(nodeID: "Ttl01", newParentID: "Brd01", pageID: nil))], in: session)
        let delete = refusal([.deleteNode(EditOperation.DeleteNode(nodeID: "Brd01"))], in: session)

        #expect(insert?.detail == .nodeLocked(nodeID: "Crd01", lockedNodeID: "Crd01", relation: .isLocked))
        #expect(move?.detail == .nodeLocked(nodeID: "Ttl01", lockedNodeID: "Crd01", relation: .insideLocked))
        #expect(delete?.detail == .nodeLocked(nodeID: "Brd01", lockedNodeID: "Crd01", relation: .holdsLocked))
    }

    @Test("An edit whose later operation a lock refuses applies none of them")
    func refusalIsWholeEdit() throws {
        let session = try makeSession()

        let refused = refusal([set("Lse01", ["common.opacity": 0.5]), set("Crd01", ["common.opacity": 0.5])], in: session)

        #expect(refused?.code == .nodeLocked)
        #expect(session.document.node(id: "Lse01")?.common.opacity == nil)
    }

    // MARK: - Local edits the lock allows

    @Test("Raw local writes of lock-exempt properties commit: unlock, visibility and name")
    func exemptWritesCommit() throws {
        let session = try makeSession()

        #expect(refusal([set("Ttl01", ["common.name": "Heading"])], in: session) == nil)
        #expect(refusal([set("Crd01", ["common.enabled": false])], in: session) == nil)
        #expect(refusal([set("Crd01", [PenMetadata.WoodcaseKey.locked.propertyPath: false])], in: session) == nil)

        #expect(session.document.node(id: "Ttl01")?.common.name == "Heading")
        #expect(session.document.node(id: "Crd01")?.isLocked == false)
    }

    // MARK: - What applies unchecked

    @Test("Undo and redo of an edit made before a lock apply through it")
    func undoAndRedoApplyThroughALock() throws {
        let session = try makeSession()
        let lockPath = PenMetadata.WoodcaseKey.locked.propertyPath
        try session.submit(.local(LocalEdit(operations: [set("Lse01", ["common.opacity": 0.5])])))
        try session.submit(.local(LocalEdit(operations: [set("Lse01", [lockPath: true])], undoGroup: .none)))

        try session.submit(.undo)
        #expect(session.document.node(id: "Lse01")?.common.opacity == nil)
        try session.submit(.redo)
        #expect(session.document.node(id: "Lse01")?.common.opacity == .literal(0.5))
        #expect(session.document.node(id: "Lse01")?.isLocked == true)
    }

    @Test("A collaborator's write to a locked node applies, so replicas converge")
    func remoteWriteApplies() throws {
        let session = try makeSession(collaborative: true)
        let peer = try SessionTestPeer(claude, document: LockFixture.document().materialize())

        try session.submit(.remote(peer.edit(set("Ttl01", ["kind.width": 80])), from: claude))

        #expect(try NodePropertyCodec.value(at: "kind.width", of: #require(session.document.node(id: "Ttl01"))) == 80)
    }

    @Test("A file merge that writes a locked node applies")
    func fileMergeApplies() throws {
        let session = try makeSession()
        let theirs = try LockFixture.document()
        try theirs.apply(set("Crd01", ["common.opacity": 0.5]))

        try session.submit(.file(theirs.materialize(), author: claude))

        #expect(session.document.node(id: "Crd01")?.common.opacity == .literal(0.5))
    }
}
