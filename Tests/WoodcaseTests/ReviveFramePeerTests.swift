//
//  ReviveFramePeerTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

@MainActor
struct ReviveFramePeerTests {
    private func frame(_ id: String, _ children: [PenNode] = []) -> PenNode {
        PenNode(id: id, common: PenNodeCommon(name: id), kind: .frame(PenNode.FrameData(children: children)))
    }

    @Test("Undoing a delete brings a concurrently inserted child back on every replica", .disabled("Issue lO7qij"))
    func reviveResettlesOrphans() throws {
        let seed = PenDocument(children: [frame("f1"), frame("f2")])
        let a = EditableDocument(from: seed, peerID: PeerID(rawValue: "aaa"))
        let b = EditableDocument(from: seed, peerID: PeerID(rawValue: "bbb"))
        let delete = try a.applyLocal(.deleteNode(EditOperation.DeleteNode(nodeID: "f1")))
        let insert = try b.applyLocal(.insertNode(EditOperation.InsertNode(node: frame("n1"), parentID: "f1", pageID: nil)))
        a.applyRemote(insert)
        b.applyRemote(delete)
        #expect(a.parents["n1"] == b.parents["n1"])
        let revive = try a.applyLocal(.insertNode(EditOperation.InsertNode(node: frame("f1"), parentID: nil, index: 0, pageID: nil)))
        b.applyRemote(revive)
        #expect(a.parents["n1"] == b.parents["n1"])
        #expect(a.rootIDs(onPage: a.firstPageID) == b.rootIDs(onPage: b.firstPageID))
    }
}
