//
//  CRDTReservedIDTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// The ids collaboration takes: any page id a file parses, a slash included, except the
/// id of the replica's page list, ``CRDTDocument/rootListID``.
@MainActor
struct CRDTReservedIDTests {
    private static let ana = PeerID(rawValue: "ana")
    private static let refusal = EditingError.invalidNodeID(id: "__root__")

    /// A file holding the reserved id, on a page or on a node.
    private static func reserved(_ holder: String) -> PenDocument {
        let page = PenPage(
            id: holder == "page" ? "__root__" : "pgX", name: "R",
            children: [CRDTPagePeers.frame(holder == "node" ? "__root__" : "fx1", [])]
        )
        return PenDocument(version: "2.26", pages: [PenPage(id: "pgA", name: "A", children: []), page])
    }

    private static func slashed() -> PenDocument {
        PenDocument(version: "2.26", pages: [
            PenPage(id: "a/b", name: "S", children: [CRDTPagePeers.rect("sl1")]),
            PenPage(id: "pgZ", name: "Z", children: []),
        ])
    }

    @Test("A document holding the reserved id cannot be made collaborative", arguments: ["page", "node"])
    func makeCollaborative(holder: String) {
        let document = EditableDocument(from: Self.reserved(holder))

        #expect(throws: Self.refusal) { try document.makeCollaborative(peerID: Self.ana) }
        #expect(document.crdtDocument == nil)
    }

    @Test("A replica seeded with the reserved id refuses every edit and gives no transfer", arguments: ["page", "node"])
    func seeded(holder: String) {
        let document = EditableDocument(from: Self.reserved(holder), peerID: Self.ana)
        let before = document.materialize()

        #expect(throws: Self.refusal) {
            try document.applyLocal(.updatePage(EditOperation.UpdatePage(pageID: "pgA", name: "x", extras: PenExtras())))
        }
        #expect(document.materialize() == before)
        #expect(document.stateTransfer() == nil)
    }

    @Test("A collaborative insert of a node under the reserved id is refused",
          arguments: ["insert", "page", "replace"])
    func localInsert(shape: String) {
        let peers = CRDTPagePeers()
        let node = CRDTPagePeers.frame("__root__", [])
        let operation: EditOperation = switch shape {
        case "insert": .insertNode(EditOperation.InsertNode(node: node, parentID: "fa1", pageID: nil))
        case "page": .insertPage(EditOperation.InsertPage(page: PenPage(id: "pgN", name: "N", children: [node])))
        default: .replaceSubtree(EditOperation.ReplaceSubtree(node: CRDTPagePeers.frame("fa1", [node])))
        }

        #expect(throws: Self.refusal) { try peers[0].applyLocal(operation) }
        #expect(peers[0].pendingOperations(since: VectorClock()).isEmpty)
    }

    @Test("A peer's node under the reserved id is refused at the boundary")
    func remoteNode() {
        let document = EditableDocument(from: CRDTPagePeers.document(), peerID: Self.ana)
        let create = CRDTOperation(
            id: Timestamp(time: 50, peerID: PeerID(rawValue: "bo")), dependencies: VectorClock(),
            payload: .createNode(CRDTOperation.CreateNode(node: CRDTPagePeers.frame("__root__", []), parentID: "pgA"))
        )

        #expect(document.applyRemote(create) == .invalidPageID("__root__"))
    }

    @Test("Peers take the delete of a page whose id holds a slash, and its undo, which authoring one is not")
    func slashDeleteAndUndo() throws {
        let peers = CRDTPagePeers(document: Self.slashed())

        try peers.edit(0, .deletePage(EditOperation.DeletePage(pageID: "a/b")))
        try peers.sync()
        try peers.submit(.undo, on: 0)
        try peers.sync()

        #expect(peers.pages(1) == ["a/b", "pgZ"])
        #expect(peers[0].materialize() == peers[1].materialize())
        #expect(throws: EditingError.invalidNodeID(id: "c/d")) {
            try peers[0].applyLocal(.insertPage(EditOperation.InsertPage(page: PenPage(id: "c/d", name: "N"))))
        }
    }

    @Test("A file follow takes a page whose id holds a slash")
    func slashFollow() throws {
        let start = PenDocument(version: "2.26", pages: [PenPage(id: "pgZ", name: "Z", children: [])])
        let session = DocumentSession(
            document: start, author: Author(name: "ana", peerID: Self.ana), file: nil,
            collaborative: true, merger: .threeWay
        )
        var after = Self.slashed()
        after.pages.reverse()

        let change = try session.commitFile(after, author: nil)
        let peer = EditableDocument(from: start, peerID: PeerID(rawValue: "bo"))

        #expect(peer.applyRemote(change.broadcast).isEmpty)
        #expect(peer.materialize() == after)
    }
}
