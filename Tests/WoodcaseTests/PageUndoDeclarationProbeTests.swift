//
//  PageUndoDeclarationProbeTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// An open defect the page fuzz found, not particular to pages: a node put into a frame
/// or group written without a `children` key, then undone, leaves `"children": []`.
@MainActor
struct PageUndoDeclarationProbeTests {
    @Test(
        "Undoing an insert into a container without a child list restores its bytes",
        .disabled("Issue Rn6vqR")
    )
    func insertIntoUndeclaredList() throws {
        let json = Data(#"{"version":"2.26","children":[{"type":"frame","id":"bare1","width":10,"height":10}]}"#.utf8)
        let session = try DocumentSession(document: PenParser.parse(json), author: Author(name: "ana", peerID: PeerID(rawValue: "ana")))
        let original = try PageProofFixture.bytes(session.document)

        try session.submit(.local(LocalEdit(operations: [.insertNode(EditOperation.InsertNode(
            node: PenNode(id: "kid01", common: PenNodeCommon(), kind: .rectangle(PenNode.RectangleData())),
            parentID: "bare1", pageID: nil
        ))])))
        try session.submit(.undo)

        #expect(try PageProofFixture.bytes(session.document) == original)
    }
}
