//
//  CRDTPageConvergenceTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// The conflict table of the pages design (`project/2026-12-02-pen-2.0-pages-design.md`,
/// section 5), between replicas that edit without having seen each other.
@MainActor
struct CRDTPageConvergenceTests {
    private static let removeB = EditOperation.deletePage(EditOperation.DeletePage(pageID: "pgB"))

    private static func insert(_ node: PenNode, page: String? = nil, parent: String? = nil) -> EditOperation {
        .insertNode(EditOperation.InsertNode(node: node, parentID: parent, pageID: page))
    }

    private static func move(_ node: String, to page: String, index: Int? = nil) -> EditOperation {
        .moveNode(EditOperation.MoveNode(nodeID: node, index: index, pageID: page))
    }

    private static func delete(_ page: String) -> EditOperation {
        .deletePage(EditOperation.DeletePage(pageID: page))
    }

    private static func rename(_ page: String, _ name: String) -> EditOperation {
        .updatePage(EditOperation.UpdatePage(pageID: page, name: name, extras: PenExtras()))
    }

    @Test("A page inserted with its boards, renamed and moved, reaches every replica")
    func pageOperations() throws {
        let peers = CRDTPagePeers()
        let page = PenPage(
            id: "pgNew", name: "New",
            children: [CRDTPagePeers.rect("new1"), CRDTPagePeers.frame("new2", [CRDTPagePeers.rect("new3")])],
            extras: PenExtras(["zz": .int(1)])
        )
        try peers.edit(0, .insertPage(EditOperation.InsertPage(page: page, index: 1)))
        try peers.sync()
        #expect(peers.pages(1) == ["pgA", "pgNew", "pgB", "pgC"])
        #expect(peers.boards("pgNew", on: 1) == ["new1", "new2"])
        try peers.expectConverged()

        try peers.edit(1, .movePage(EditOperation.MovePage(pageID: "pgNew", index: 3)), Self.rename("pgNew", "Last"))
        try peers.edit(1, Self.move("new1", to: "pgA", index: 0))
        try peers.sync()
        #expect(peers.pages(0) == ["pgA", "pgB", "pgC", "pgNew"])
        #expect(peers[0].page(id: "pgNew")?.name == "Last")
        #expect(peers.boards("pgA").first == "new1")
        try peers.expectConverged()
    }

    @Test("A board inserted into a page being deleted lands on the first page, and undo returns it")
    func deleteRacingInsert() throws {
        let peers = CRDTPagePeers()
        try peers.edit(0, Self.removeB)
        try peers.edit(1, Self.insert(CRDTPagePeers.rect("late"), page: "pgB"))
        try peers.sync()
        #expect(peers.pages(0) == ["pgA", "pgC"])
        #expect(peers.boards("pgA") == ["ra1", "fa1", "late"])
        #expect(peers[0].nodes["rb1"] == nil)
        try peers.expectConverged()

        try peers.submit(.undo, on: 0)
        try peers.sync()
        #expect(peers.pages(0) == ["pgA", "pgB", "pgC"])
        #expect(Set(peers.boards("pgB")) == ["rb1", "rb2", "fb1", "late"])
        #expect(peers.boards("pgA") == ["ra1", "fa1"])
        try peers.expectConverged()
    }

    @Test("A board moved into a page being deleted lands on the first page")
    func deleteRacingMoveIn() throws {
        let peers = CRDTPagePeers()
        try peers.edit(0, Self.removeB)
        try peers.edit(1, Self.move("rc1", to: "pgB"))
        try peers.sync()
        #expect(peers.boards("pgA") == ["ra1", "fa1", "rc1"])
        #expect(peers.boards("pgC").isEmpty)
        try peers.expectConverged()
    }

    @Test("A board moved out of a page being deleted is deleted with it")
    func deleteRacingMoveOut() throws {
        let peers = CRDTPagePeers()
        try peers.edit(0, Self.removeB)
        try peers.edit(1, Self.move("rb1", to: "pgC"))
        try peers.sync()
        #expect(peers[0].nodes["rb1"] == nil)
        #expect(peers.boards("pgC") == ["rc1"])
        try peers.expectConverged()
    }

    @Test("An edit on a board of a deleted page goes with it, and the undo brings the board back")
    func deleteRacingEdit() throws {
        let peers = CRDTPagePeers()
        try peers.edit(0, Self.removeB)
        try peers.edit(1, .setProperties(EditOperation.SetProperties(nodeID: "rb1", properties: ["common.name": "kept"])))
        try peers.sync()
        #expect(peers[0].nodes["rb1"] == nil)
        try peers.expectConverged()

        try peers.submit(.undo, on: 0)
        try peers.sync()
        #expect(peers[0].nodes["rb1"] != nil)
        try peers.expectConverged()
    }

    @Test("A node orphaned inside a frame deleted on a later page goes to that page")
    func orphanKeepsItsPage() throws {
        let peers = CRDTPagePeers()
        try peers.edit(0, .deleteNode(EditOperation.DeleteNode(nodeID: "fb1")))
        try peers.edit(1, Self.insert(CRDTPagePeers.rect("orph"), parent: "fb1"))
        try peers.sync()
        #expect(peers.boards("pgB") == ["rb1", "rb2", "orph"])
        try peers.expectConverged()
    }

    @Test("An orphan follows the deleted frame's page when a peer's move of the frame wins")
    func orphanFollowsDeadAncestor() throws {
        let peers = CRDTPagePeers(3)
        try peers.edit(1, Self.insert(CRDTPagePeers.rect("orph"), parent: "fb1"))
        try peers.edit(0, .deleteNode(EditOperation.DeleteNode(nodeID: "fb1")))
        try peers.edit(2, Self.move("fb1", to: "pgC"))
        try peers.sync()
        try peers.expectConverged()
        let page = peers[0].pageID(containing: "orph")
        #expect(page == "pgC" || page == "pgB")
    }

    @Test("Concurrent deletes leaving no page keep the page whose delete is newest, without what they deleted")
    func keptPage() throws {
        let peers = CRDTPagePeers()
        try peers.edit(0, Self.delete("pgA"))
        try peers.edit(0, Self.delete("pgB"))
        try peers.edit(1, Self.delete("pgC"))
        try peers.sync()
        #expect(peers.pages(0).count == 1)
        let kept = try #require(peers.pages(0).first)
        #expect(["pgB", "pgC"].contains(kept))
        #expect(peers.boards(kept).isEmpty)
        #expect(peers[0].nodes.isEmpty)
        #expect(peers[0].page(id: kept)?.name == (kept == "pgB" ? "B" : "C"))
        try peers.expectConverged()
    }

    @Test("A kept page takes a rename and a board; a new page drops it and takes the board")
    func keptPageIsDerived() throws {
        let peers = CRDTPagePeers()
        try peers.edit(0, Self.delete("pgA"), Self.delete("pgB"))
        try peers.edit(1, Self.delete("pgC"))
        try peers.sync()
        let kept = try #require(peers.pages(0).first)

        try peers.edit(0, Self.rename(kept, "Survivor"))
        try peers.edit(1, Self.insert(CRDTPagePeers.rect("on1"), page: kept))
        try peers.sync()
        #expect(peers[0].page(id: kept)?.name == "Survivor")
        #expect(peers.boards(kept) == ["on1"])
        try peers.expectConverged()

        try peers.edit(1, .insertPage(EditOperation.InsertPage(page: PenPage(id: "pgNew", name: "N"))))
        try peers.sync()
        #expect(peers.pages(0) == ["pgNew"])
        #expect(peers.boards("pgNew") == ["on1"])
        try peers.expectConverged()
    }

    @Test("Both deleters of the last two pages undo, and every page and board comes back")
    func undoAfterRemovingTheLastPages() throws {
        let peers = CRDTPagePeers()
        try peers.edit(0, Self.delete("pgC"))
        try peers.sync()
        try peers.edit(0, Self.delete("pgA"))
        try peers.edit(1, Self.delete("pgB"))
        try peers.sync()
        #expect(peers.pages(0).count == 1)
        try peers.expectConverged()

        let first = try peers.submit(.undo, on: 0)
        let second = try peers.submit(.undo, on: 1)
        #expect(first.unrestored.isEmpty)
        #expect(second.unrestored.isEmpty)
        try peers.sync()
        #expect(Set(peers.pages(0)) == ["pgA", "pgB"])
        #expect(peers.boards("pgA") == ["ra1", "fa1"])
        #expect(peers.boards("pgB") == ["rb1", "rb2", "fb1"])
        try peers.expectConverged()
    }

    @Test("The deleter of the kept page undoes over it")
    func undoOverKeptPage() throws {
        let peers = CRDTPagePeers()
        try peers.edit(0, Self.delete("pgA"), Self.delete("pgC"))
        try peers.edit(1, Self.delete("pgB"))
        try peers.sync()
        let kept = try #require(peers.pages(0).first)
        let owner = kept == "pgB" ? 1 : 0

        let change = try peers.submit(.undo, on: owner)
        #expect(change.unrestored.isEmpty)
        try peers.sync()
        #expect(peers.pages(0).contains(kept))
        #expect(!peers.boards(kept).isEmpty)
        try peers.expectConverged()
    }

    @Test("Two renames, two reorders and one board sent to two pages all converge")
    func lastWriterWins() throws {
        let peers = CRDTPagePeers()
        try peers.edit(0, Self.rename("pgA", "Ana"), .movePage(EditOperation.MovePage(pageID: "pgC", index: 0)))
        try peers.edit(0, Self.move("ra1", to: "pgB"))
        try peers.edit(1, Self.rename("pgA", "Bo"), .movePage(EditOperation.MovePage(pageID: "pgC", index: 1)))
        try peers.edit(1, Self.move("ra1", to: "pgC"))
        try peers.sync()
        try peers.expectConverged()
        #expect(Set(peers.pages(0)) == ["pgA", "pgB", "pgC"])
        #expect(peers[0].allRootIDs.count(where: { $0 == "ra1" }) == 1)
    }

    @Test("A deleted node's id taken by a page converges with a peer's edit of the node")
    func idReusedAcrossKinds() throws {
        let peers = CRDTPagePeers()
        try peers.edit(0, .deleteNode(EditOperation.DeleteNode(nodeID: "rc1")))
        try peers.edit(0, .insertPage(EditOperation.InsertPage(page: PenPage(id: "rc1", name: "Was a rect"))))
        try peers.edit(1, .setProperties(EditOperation.SetProperties(nodeID: "rc1", properties: ["common.name": "late"])))
        try peers.sync()
        #expect(peers[0].nodes["rc1"] == nil)
        #expect(peers.pages(0).contains("rc1"))
        try peers.expectConverged()

        try peers.submit(.undo, on: 0)
        try peers.submit(.undo, on: 0)
        try peers.sync()
        #expect(peers[0].nodes["rc1"] != nil)
        #expect(!peers.pages(0).contains("rc1"))
        try peers.expectConverged()
    }

    @Test("A collaborative page delete detaches instances elsewhere on every replica")
    func detachingPageDelete() throws {
        var component = CRDTPagePeers.frame("cmp01", [CRDTPagePeers.rect("lbl01")])
        component.common.reusable = true
        let document = PenDocument(version: "2.26", pages: [
            PenPage(id: "pgA", name: "A", children: [
                PenNode(id: "ins01", common: PenNodeCommon(), kind: .ref(PenNode.RefData(ref: "cmp01"))),
            ]),
            PenPage(id: "pgB", name: "B", children: [
                component,
                PenNode(id: "ins02", common: PenNodeCommon(), kind: .ref(PenNode.RefData(ref: "cmp01"))),
            ]),
        ])
        let peers = CRDTPagePeers(document: document)
        try peers.edit(0, .deletePage(EditOperation.DeletePage(pageID: "pgB", instances: .detach)))
        try peers.sync()
        // A detach gives the copy ids of its own.
        #expect(peers.boards("pgA", on: 1).compactMap { peers[1].nodes[$0]?.kind.typeName } == ["frame"])
        #expect(peers[1].nodes["cmp01"] == nil)
        try peers.expectConverged()

        let undo = try peers.submit(.undo, on: 0)
        #expect(undo.unrestored.isEmpty)
        try peers.sync()
        #expect(peers[1].nodes["ins01"]?.kind.typeName == "ref")
        #expect(peers.boards("pgB", on: 1) == ["cmp01", "ins02"])
        try peers.expectConverged()
    }
}
