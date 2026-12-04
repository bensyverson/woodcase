//
//  CRDTPageSessionTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Collaborative sessions over documents of several pages: history, file follow and
/// joining.
@MainActor
struct CRDTPageSessionTests {
    private static func delete(_ page: String) -> EditOperation {
        .deletePage(EditOperation.DeletePage(pageID: page))
    }

    private static func insertPage(_ id: String, index: Int? = nil) -> EditOperation {
        .insertPage(EditOperation.InsertPage(page: PenPage(id: id, name: id), index: index))
    }

    @Test("Undoing a page insert that took a kept page's boards is left unrestored, losing nothing")
    func undoKeepsAdoptedBoards() throws {
        let peers = CRDTPagePeers()
        try peers.edit(0, Self.delete("pgA"), Self.delete("pgB"))
        try peers.edit(1, Self.delete("pgC"))
        try peers.sync()
        let kept = try #require(peers.pages(0).first)
        try peers.edit(0, .insertNode(EditOperation.InsertNode(node: CRDTPagePeers.rect("on1"), pageID: kept)))
        try peers.sync()
        try peers.edit(1, Self.insertPage("pgNew"))
        try peers.edit(1, Self.insertPage("pgTwo"))
        try peers.sync()
        #expect(peers.boards("pgNew") == ["on1"])

        try peers.submit(.undo, on: 1)
        let undo = try peers.submit(.undo, on: 1)

        #expect(!undo.unrestored.isEmpty || !undo.kept.isEmpty)
        #expect(peers[1].nodes["on1"] != nil)
        try peers.sync()
        try peers.expectConverged()
    }

    @Test("Undoing a page insert keeps a page a peer's delete sent orphans to")
    func undoKeepsOrphans() throws {
        let peers = CRDTPagePeers(3)
        try peers.edit(0, Self.insertPage("pgNew", index: 0))
        try peers.sync()
        try peers.edit(1, Self.delete("pgB"))
        try peers.edit(2, .insertNode(EditOperation.InsertNode(node: CRDTPagePeers.rect("late"), pageID: "pgB")))
        try peers.sync()
        #expect(peers.boards("pgNew") == ["late"])

        try peers.submit(.undo, on: 0)

        #expect(peers.pages(0).contains("pgNew"))
        try peers.sync()
        try peers.expectConverged()
    }

    @Test("An edit of pages made before sharing is undone through the replica")
    func undoBeforeSharing() throws {
        let session = DocumentSession(document: CRDTPagePeers.document(), author: Author(name: "ana", peerID: PeerID(rawValue: "ana")))
        try session.submit(.local(LocalEdit(operations: [Self.delete("pgB")])))
        try session.makeCollaborative()
        let joiner = try EditableDocument(joining: #require(session.document.stateTransfer()), peerID: PeerID(rawValue: "bo"))

        let undo = try session.submit(.undo)

        #expect(undo.unrestored.isEmpty)
        #expect(session.document.pages.map(\.id) == ["pgA", "pgB", "pgC"])
        joiner.applyRemote(undo.broadcast)
        #expect(joiner.materialize() == session.document.materialize())
    }

    @Test("A shared session takes a file that adds, renames and removes pages, and tells its peers")
    func fileMergeOfPages() throws {
        let before = CRDTPagePeers.document()
        var after = before
        after.pages.remove(at: 2)
        after.pages[1].name = "Renamed"
        after.pages.append(PenPage(id: "pgNew", name: "New", children: [CRDTPagePeers.rect("new1")]))
        let ana = Author(name: "ana", peerID: PeerID(rawValue: "ana"))
        let session = DocumentSession(document: before, author: ana, collaborative: true, merger: .threeWay)
        let peer = SessionTestPeer(Author(name: "bo", peerID: PeerID(rawValue: "bo")), document: before)

        let change = try session.commitFile(after, author: nil)
        peer.receive(change)

        #expect(change.conflicts.isEmpty)
        #expect(session.document.materialize() == after)
        #expect(peer.replica.materialize() == after)
        #expect(!session.hasUnsyncedChanges)
    }

    @Test("A replica joins a document of several pages and converges with later edits")
    func joiningSeveralPages() throws {
        let peers = CRDTPagePeers()
        try peers.edit(0, Self.delete("pgC"))
        let transfer = try #require(peers[0].stateTransfer())
        let data = try JSONEncoder().encode(transfer)
        let joiner = try EditableDocument(
            joining: JSONDecoder().decode(CRDTStateTransfer.self, from: data), peerID: PeerID(rawValue: "join")
        )
        let more = try peers.edit(0, Self.insertPage("pgNew", index: 0))
        joiner.applyRemote(more.broadcast)

        #expect(try PenParser.encodeCanonical(joiner.materialize()) == PenParser.encodeCanonical(peers[0].materialize()))
    }

    @Test("A replica joins a session whose only page is a kept one")
    func joiningKeptPage() throws {
        let peers = CRDTPagePeers()
        try peers.edit(0, Self.delete("pgA"), Self.delete("pgB"))
        try peers.edit(1, Self.delete("pgC"))
        try peers.sync()
        let transfer = try #require(peers[0].stateTransfer())

        let joiner = try EditableDocument(joining: transfer, peerID: PeerID(rawValue: "join"))

        #expect(joiner.pages.map(\.id) == peers.pages(0))
    }

    @Test("A shared session of several pages saves to its file")
    func sharedSave() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("crdt-pages-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("board.pen")
        let document = CRDTPagePeers.document()
        try PenParser.encodeForFile(document).write(to: url)
        let session = DocumentSession(
            editing: EditableDocument(from: document, peerID: PeerID(rawValue: "ana")),
            author: Author(name: "ana", peerID: PeerID(rawValue: "ana")), file: url, synced: document
        )
        let change = try session.submit(.local(LocalEdit(operations: [Self.delete("pgB")])))

        try await PenFileTransaction.save(
            session.snapshot(), changes: [change], to: url, log: ActivityLog(home: folder.appendingPathComponent("home"))
        )

        #expect(try PenParser.parse(Data(contentsOf: url)).pages.map(\.id) == ["pgA", "pgC"])
    }
}
