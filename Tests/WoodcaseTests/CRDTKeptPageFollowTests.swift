//
//  CRDTKeptPageFollowTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A file followed by a session that shows a kept page: the page is re-created for good
/// before the file's operations, so nothing the file holds is lost.
@MainActor
struct CRDTKeptPageFollowTests {
    private static let kept = "pgB"

    private static func start() -> PenDocument {
        PenDocument(version: "2.26", pages: [
            PenPage(id: "pgA", name: "A", children: []),
            PenPage(id: "pgB", name: "B", children: [CRDTPagePeers.rect("rb1")]),
        ])
    }

    /// Two peers that each deleted the other's page and synced, so both show `pgB` kept,
    /// the first sharing a file that holds exactly what it shows.
    private static func keptPair() throws -> (follower: DocumentSession, peer: DocumentSession, file: PenDocument) {
        let sessions = ["ana", "bo"].map {
            DocumentSession(
                document: start(), author: Author(name: $0, peerID: PeerID(rawValue: $0)), file: nil,
                collaborative: true, merger: .threeWay
            )
        }
        let first = try sessions[0].submit(.local(LocalEdit(operations: [
            .deletePage(EditOperation.DeletePage(pageID: "pgA")),
        ])))
        let second = try sessions[1].submit(.local(LocalEdit(operations: [
            .deletePage(EditOperation.DeletePage(pageID: "pgB")),
        ])))
        _ = try sessions[0].submit(.remote(second.broadcast, from: sessions[1].author))
        _ = try sessions[1].submit(.remote(first.broadcast, from: sessions[0].author))
        let file = sessions[0].document.materialize()
        let follower = DocumentSession(
            editing: sessions[0].document, author: sessions[0].author, file: nil, synced: file, merger: .threeWay
        )
        return (follower, sessions[1], file)
    }

    private static func followed(_ shape: String, from file: PenDocument) -> PenDocument {
        var after = file
        let new = PenPage(id: "pgNew", name: "New", children: [CRDTPagePeers.rect("new1")])
        switch shape {
        case "add": after.pages.append(new)
        case "replace": after.pages = [new]
        case "addAndBoard":
            after.pages[0].children.append(CRDTPagePeers.rect("onKept"))
            after.pages.append(new)
        default:
            // The new page's id is taken by a node of the kept page, which moves aside.
            after.pages[0].children = [CRDTPagePeers.rect("pgNew")]
            after.pages.append(PenPage(id: "rb9", name: "Nine", children: []))
        }
        return after
    }

    @Test("The follow leaves the document as the file, on every replica, and has nothing left to take",
          arguments: ["add", "replace", "addAndBoard", "reuse"])
    func follows(shape: String) throws {
        let (follower, peer, file) = try Self.keptPair()
        let after = Self.followed(shape, from: file)

        let change = try follower.commitFile(after, author: nil)
        let received = try peer.submit(.remote(change.broadcast, from: follower.author))

        #expect(received.rejected.isEmpty)
        #expect(follower.document.materialize() == after)
        #expect(peer.document.materialize() == after)
        peer.document.reconcileChildrenWithParents()
        #expect(peer.document.materialize() == after)
        #expect(!follower.hasUnsyncedChanges)
        #expect(try follower.commitFile(after, author: nil).applied.isEmpty)
    }

    @Test("A peer whose concurrent page had dropped the kept one gets it back")
    func peerThatDroppedIt() throws {
        let (follower, peer, file) = try Self.keptPair()
        let added = try peer.submit(.local(LocalEdit(operations: [
            .insertPage(EditOperation.InsertPage(page: PenPage(id: "pgC", name: "C", children: []))),
        ])))

        let change = try follower.commitFile(Self.followed("add", from: file), author: nil)
        _ = try peer.submit(.remote(change.broadcast, from: follower.author))
        _ = try follower.submit(.remote(added.broadcast, from: peer.author))

        #expect(follower.document.materialize() == peer.document.materialize())
        #expect(Set(follower.document.pages.map(\.id)) == [Self.kept, "pgNew", "pgC"])
    }

    @Test("The kept page is re-created only by a follow that adds another")
    func recreatedOnlyWhenNeeded() throws {
        let (follower, _, file) = try Self.keptPair()
        var board = file
        board.pages[0].children.append(CRDTPagePeers.rect("onKept"))
        func recreates(_ change: CommittedChange) -> Bool {
            change.applied.contains {
                if case let .insertPage(op) = $0.forward {
                    op.page.id == Self.kept
                } else {
                    false
                }
            }
        }

        let first = try follower.commitFile(board, author: nil)
        let second = try follower.commitFile(Self.followed("add", from: board), author: nil)

        #expect(!recreates(first))
        #expect(recreates(second))
    }
}
