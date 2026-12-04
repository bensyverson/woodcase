//
//  CRDTPageReuseTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// An id reused from a node to a page: an operation that changes the page's place in the
/// replicated tree re-places the nodes that read their page through it.
@MainActor
struct CRDTPageReuseTests {
    /// Enough edits on one peer that what it does next is newer than what the others do.
    private static func advance(_ peers: CRDTPagePeers, _ index: Int) throws -> [CRDTOperation] {
        try (0 ..< 30).flatMap { step in
            try edit(peers, index, .updatePage(EditOperation.UpdatePage(pageID: "pgC", name: "x\(step)", extras: PenExtras())))
        }
    }

    private static func edit(_ peers: CRDTPagePeers, _ index: Int, _ operations: EditOperation...) throws -> [CRDTOperation] {
        try peers.sessions[index].submit(.local(LocalEdit(operations: operations))).broadcast
    }

    private static func insert(_ id: String, parent: String? = nil, page: String? = nil) -> EditOperation {
        .insertNode(EditOperation.InsertNode(node: CRDTPagePeers.rect(id), parentID: parent, pageID: page))
    }

    private static func delete(_ node: String) -> EditOperation {
        .deleteNode(EditOperation.DeleteNode(nodeID: node))
    }

    private static func page(_ id: String) -> EditOperation {
        .insertPage(EditOperation.InsertPage(page: PenPage(id: id, name: id)))
    }

    /// Expects a replica that heard the operations in two batches to place a node as one
    /// that heard them at once does, and as its own whole reconciliation does.
    private static func expectAlike(
        _ first: [CRDTOperation], then second: [CRDTOperation], node: String,
        sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
        let late = EditableDocument(from: CRDTPagePeers.document(), peerID: PeerID(rawValue: "late"))
        late.applyRemote(first)
        late.applyRemote(second)
        let fresh = EditableDocument(from: CRDTPagePeers.document(), peerID: PeerID(rawValue: "fresh"))
        fresh.applyRemote(first + second)
        let read = late.pageID(containing: node)
        #expect(read == fresh.pageID(containing: node), sourceLocation: sourceLocation)
        late.reconcileChildrenWithParents()
        #expect(late.pageID(containing: node) == read, sourceLocation: sourceLocation)
    }

    @Test("A late move of a node whose id became a page re-places what the dead page left")
    func lateMoveOfPage() throws {
        let peers = CRDTPagePeers(3)
        let moves = try Self.advance(peers, 1) + Self.edit(
            peers, 1, .moveNode(EditOperation.MoveNode(nodeID: "ra1", newParentID: "fb1", pageID: nil))
        )
        let reuse = try Self.edit(peers, 0, Self.delete("ra1"), Self.page("ra1"))
        peers[2].applyRemote(reuse)
        let board = try Self.edit(peers, 2, Self.insert("on1", page: "ra1"))
        let removal = try Self.edit(peers, 0, .deletePage(EditOperation.DeletePage(pageID: "ra1")))

        try Self.expectAlike(reuse + board + removal, then: moves, node: "on1")
    }

    @Test("A late page create that loses to a delete re-places the id's orphans")
    func lateCreateOfPage() throws {
        let peers = CRDTPagePeers(3)
        let setup = try Self.edit(peers, 0, .moveNode(EditOperation.MoveNode(nodeID: "fa1", newParentID: "fb1", pageID: nil)))
        peers[1].applyRemote(setup)
        peers[2].applyRemote(setup)
        let orphan = try Self.edit(peers, 2, Self.insert("kid", parent: "fa1"))
        let removal = try Self.advance(peers, 1) + Self.edit(peers, 1, Self.delete("fa1"))
        let reuse = try Self.edit(peers, 0, Self.delete("fa1"), Self.page("fa1"))

        try Self.expectAlike(setup + orphan + removal, then: reuse, node: "kid")
    }
}
