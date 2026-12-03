//
//  PageRefusalTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// What refuses page work: a lock under a deleted page, and a peer's operation on a
/// document of several pages.
@MainActor
struct PageRefusalTests {
    @Test("A page holding a locked node cannot be deleted; moving it, or another page's delete, can")
    func lockedPageDelete() throws {
        let document = try EditableDocument(from: PageProofFixture.document())
        try document.apply(.setProperties(EditOperation.SetProperties(nodeID: "dsh01", properties: ["common.locked": .bool(true)])))
        let session = DocumentSession(
            document: document.materialize(), author: Author(name: "ana", peerID: PeerID(rawValue: "ana"))
        )
        let delete = EditOperation.deletePage(EditOperation.DeletePage(pageID: "pgSix"))
        let before = session.document.materialize()

        let refusal = #expect(throws: EditRefusal.self) {
            try EditPlanner.refuseLockedWrites([delete], in: session.document)
        }
        #expect(refusal?.code == .nodeLocked)
        #expect(throws: (any Error).self) { try session.submit(.local(LocalEdit(operations: [delete]))) }
        #expect(session.document.materialize() == before)

        try session.submit(.local(LocalEdit(operations: [
            .movePage(EditOperation.MovePage(pageID: "pgSix", index: 0)),
            .deletePage(EditOperation.DeletePage(pageID: "pgOne")),
        ])))
        #expect(session.document.pages.map(\.id) == ["pgSix", "pgTwo"])
    }

    @Test("A peer's operation on a document of several pages is refused, changing nothing")
    func remoteRefused() throws {
        let ours = try EditableDocument(from: PageProofFixture.document(), peerID: PeerID(rawValue: "ana"))
        let peer = EditableDocument(
            from: PenDocument(version: "2.26", children: [
                PenNode(id: "rect1", common: PenNodeCommon(), kind: .rectangle(PenNode.RectangleData())),
            ]),
            peerID: PeerID(rawValue: "bo")
        )
        let operations = try peer.applyLocal(
            .setProperties(EditOperation.SetProperties(nodeID: "rect1", properties: ["common.name": .string("Bo")]))
        )
        let before = try PageProofFixture.bytes(ours)

        let refused = ours.applyRemote(operations)

        #expect(!operations.isEmpty)
        #expect(refused == operations.map { _ in RemoteInputError.multiplePagesUnsupported(pages: 3) })
        #expect(ours.applyRemoteMutations(operations[0]).isEmpty)
        #expect(try PageProofFixture.bytes(ours) == before)
    }
}
