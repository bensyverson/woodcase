//
//  RemoteStructuralLayoutScopeTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A collaborator's insert, move or delete names the same layout scope the same edit
/// names locally (``StructuralLayoutScopeTests``): the spines it touches, never a full
/// pass. A host that runs its own pipeline reads ``EditableDocument/isLayoutFullyInvalidated``
/// to choose its path, so a remote insert that invalidated everything would lay out every
/// board for a one-node change. Each test also checks the incremental pass against a full
/// layout (``LayoutOracle``).
@MainActor
struct RemoteStructuralLayoutScopeTests {
    private let claude = Author(name: "claude", peerID: PeerID(rawValue: "peer-claude"))

    /// A collaborative replica of ``StructuralLayoutFixture``'s document, laid out once
    /// with its dirty tracking cleared, and a peer editing another replica of it.
    @MainActor
    private struct Replicas {
        let document: EditableDocument
        let peer: SessionTestPeer
        let recorder = RecordingTextMeasurer()

        init(peer author: Author) throws {
            let source = try PenParser.parse(StructuralLayoutFixture.json)
            document = EditableDocument(from: source, peerID: PeerID(rawValue: "peer-ana"))
            peer = SessionTestPeer(author, document: source)
            document.computeLayout(textMeasurer: recorder.measurer)
            document.clearDirtyNodes()
            recorder.reset()
        }

        /// Makes the edit on the peer and applies its operations here.
        func receive(_ operation: EditOperation) throws {
            try document.applyRemote(peer.edit(operation))
        }

        /// Lays out again and checks the result against a full layout.
        func layOut(sourceLocation: SourceLocation = #_sourceLocation) -> PenLayoutChange {
            recorder.reset()
            let change = document.computeLayout(textMeasurer: recorder.measurer)
            let full = LayoutOracle.fullLayout(of: document, textMeasurer: RecordingTextMeasurer().measurer)
            #expect(document.layoutRects == full, "incremental layout differs from full layout", sourceLocation: sourceLocation)
            return change
        }
    }

    @Test("A remote insert into one list names the spine a local insert names")
    func remoteInsertNamesItsSpine() throws {
        let replicas = try Replicas(peer: claude)
        try replicas.receive(.insertNode(EditOperation.InsertNode(
            node: StructuralLayoutFixture.text("b1Row4", "B1 row four"), parentID: "b1List", index: 1, pageID: nil
        )))
        #expect(!replicas.document.isLayoutFullyInvalidated)
        #expect(replicas.document.dirtyLayoutNodeIDs == ["b1Row4", "b1List", "B1"])
        #expect(replicas.document.structurallyEditedNodeIDs.isSuperset(of: ["b1Row4", "b1List"]))

        let change = replicas.layOut()
        #expect(change.affectedRoots == ["B1"])
        #expect(Set(change.stats.containersLaidOut) == ["b1List", "B1"])
    }

    @Test("A remote delete from one list names the spine it leaves")
    func remoteDeleteNamesItsSpine() throws {
        let replicas = try Replicas(peer: claude)
        try replicas.receive(.deleteNode(EditOperation.DeleteNode(nodeID: "b1Row2")))
        #expect(!replicas.document.isLayoutFullyInvalidated)
        #expect(replicas.document.dirtyLayoutNodeIDs == ["b1Row2", "b1List", "B1"])

        let change = replicas.layOut()
        #expect(change.affectedRoots == ["B1"])
        #expect(Set(change.stats.containersLaidOut) == ["b1List", "B1"])
        #expect(change.removed == ["b1Row2"])
    }

    @Test("A remote move between boards names both spines and nothing else")
    func remoteMoveNamesBothSpines() throws {
        let replicas = try Replicas(peer: claude)
        try replicas.receive(.moveNode(EditOperation.MoveNode(nodeID: "b1Row2", newParentID: "b4List", index: 0, pageID: nil)))
        #expect(!replicas.document.isLayoutFullyInvalidated)
        #expect(replicas.document.dirtyLayoutNodeIDs == ["b1Row2", "b1List", "B1", "b4List", "B4"])

        let change = replicas.layOut()
        #expect(change.affectedRoots == ["B1", "B4"])
        #expect(Set(change.stats.containersLaidOut) == ["b1List", "B1", "b4List", "B4"])
    }

    @Test("A remote insert of a component names the board whose dangling ref now resolves")
    func remoteComponentInsertResolvesADanglingRef() throws {
        let replicas = try Replicas(peer: claude)
        var ghost = StructuralLayoutFixture.text("Ghost", "Ghost text")
        ghost.common.reusable = true
        try replicas.receive(.insertNode(EditOperation.InsertNode(node: ghost, parentID: "b1List", pageID: nil)))
        #expect(!replicas.document.isLayoutFullyInvalidated)
        #expect(replicas.document.dirtyLayoutNodeIDs.isSuperset(of: ["Ghost", "b1List", "B1", "b4Ghost", "B4"]))

        let change = replicas.layOut()
        #expect(change.affectedRoots == ["B1", "B4"])
    }

    @Test("A remote delete of a top-level board lays out nothing and drops its rects")
    func remoteRootDeleteLaysOutNothing() throws {
        let replicas = try Replicas(peer: claude)
        try replicas.receive(.deleteNode(EditOperation.DeleteNode(nodeID: "B4")))
        #expect(!replicas.document.isLayoutFullyInvalidated)

        let change = replicas.layOut()
        #expect(change.affectedRoots.isEmpty)
        #expect(change.removed.isSuperset(of: ["B4", "b4Title", "b4List", "b4Row1"]))
    }

    @Test("A session's remote insert leaves the same layout scope as applying it directly")
    func sessionRemoteInsertIsScoped() throws {
        let source = try PenParser.parse(StructuralLayoutFixture.json)
        let session = DocumentSession(document: source, author: Author(name: "ana", peerID: PeerID(rawValue: "peer-ana")), collaborative: true)
        session.document.computeLayout(textMeasurer: RecordingTextMeasurer().measurer)
        session.document.clearDirtyNodes()
        let peer = SessionTestPeer(claude, document: source)

        let operations = try peer.edit(.insertNode(EditOperation.InsertNode(
            node: StructuralLayoutFixture.text("b1Row4", "B1 row four"), parentID: "b1List", pageID: nil
        )))
        _ = try session.submit(.remote(operations, from: claude))
        #expect(!session.document.isLayoutFullyInvalidated)
        #expect(session.document.dirtyLayoutNodeIDs == ["b1Row4", "b1List", "B1"])
    }
}
