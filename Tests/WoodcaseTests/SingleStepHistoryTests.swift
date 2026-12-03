//
//  SingleStepHistoryTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A history entry of one step needs no savepoint: the step is refused before it writes,
/// so a refused undo costs nothing the size of the document.
@MainActor
struct SingleStepHistoryTests {
    private typealias Fixture = PageMergeFixture

    @Test("A refused one-step undo writes nothing back, so the layout stays clean")
    func refusedOneStepUndo() throws {
        let session = try DocumentSession(
            document: Fixture.document(Fixture.page("pa", [Fixture.frame("box", [Fixture.rect("kid")])])).materialize(),
            author: Author(name: "ana", peerID: PeerID(rawValue: "ana"))
        )
        try session.submit(.local(LocalEdit(operations: [.deleteNode(EditOperation.DeleteNode(nodeID: "kid"))])))
        // Retyped outside the history, so the node has nowhere to go back to.
        try session.submit(.local(LocalEdit(operations: [.updateKind(EditOperation.UpdateKind(
            nodeID: "box", kind: .rectangle(PenNode.RectangleData()), emptyChildren: .absent
        ))], undoGroup: .none)))
        let cache = LayoutCache()
        session.document._layoutCache = cache
        cache.clearDirtyNodes()

        #expect(throws: EditingError.self) { try session.submit(.undo) }

        #expect(!cache.isFullyInvalidated)
        #expect(session.canUndo)
    }
}
