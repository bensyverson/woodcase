//
//  ReviveReviewProbeTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Open defects around a node brought back under its own id: red until fixed.
@MainActor
struct ReviveReviewProbeTests {
    private static let source = #"""
    {"version":"2.26","children":[
     {"type":"frame","id":"frm01","width":10,"height":10,"children":[
      {"type":"frame","id":"deep1","width":5,"height":5,"children":[]}]},
     {"type":"frame","id":"frm02","width":10,"height":10,"children":[]}]}
    """#

    private static let ana = Author(name: "ana", peerID: PeerID(rawValue: "aaa"))
    private static let bo = Author(name: "bo", peerID: PeerID(rawValue: "bbb"))

    private static func replica(_ name: String) throws -> EditableDocument {
        try EditableDocument(from: PenParser.parse(Data(source.utf8)), peerID: PeerID(rawValue: name))
    }

    private static func session(_ author: Author) throws -> DocumentSession {
        try DocumentSession(document: PenParser.parse(Data(source.utf8)), author: author, file: nil, collaborative: true)
    }

    private static func delete(_ id: String) -> EditOperation {
        .deleteNode(.init(nodeID: id))
    }

    private static func frame(_ id: String, into parentID: String?) -> EditOperation {
        .insertNode(.init(node: PenNode(id: id, common: PenNodeCommon(), kind: .frame(PenNode.FrameData())), parentID: parentID, pageID: nil))
    }

    @Test(
        "Two revivals of one id agree when the newer one's parent is the root or deleted",
        .disabled("Review of 1fca062: a winning create writes no parent link for a node the replica holds"),
        arguments: [nil, "frm02"] as [String?]
    )
    func competingRevivals(parentID: String?) throws {
        let a = try Self.replica("aaa")
        let b = try Self.replica("bbb")
        let c = try Self.replica("ccc")
        let older = try a.applyLocal(Self.delete("deep1")) + a.applyLocal(Self.frame("deep1", into: "frm01"))
        var newer = try b.applyLocal(Self.delete("deep1"))
        // Bo's revival is later in Lamport time than Ana's.
        for width in 1 ... 10 {
            newer += try b.applyLocal(.setProperties(.init(nodeID: "frm01", properties: ["kind.width": .int(width)])))
        }
        newer += try b.applyLocal(Self.frame("deep1", into: parentID))
        let gone = parentID == nil ? [] : try c.applyLocal(Self.delete("frm02"))

        let first = try Self.replica("ddd")
        let second = try Self.replica("eee")
        first.applyRemote(older)
        first.applyRemote(gone)
        first.applyRemote(newer)
        second.applyRemote(gone)
        second.applyRemote(newer)
        second.applyRemote(older)

        #expect(first.parents["deep1"] == second.parents["deep1"])
        #expect(first.children == second.children)
        #expect(first.firstPageRootIDs == second.firstPageRootIDs)
    }

    @Test(
        "Undoing a delete says so when the replicated tree refuses the node its place",
        .disabled("Review of 1fca062: an insert is not weighed for a replicated loop, and lands at the root")
    )
    func refusedPlaceIsReported() throws {
        let a = try Self.session(Self.ana)
        let b = try Self.session(Self.bo)
        let deleted = try a.submit(.local(LocalEdit(operations: [Self.delete("deep1")]))).broadcast
        // Bo takes deep1 out of frm01 and puts frm01 inside it.
        let moved = try b.submit(.local(LocalEdit(operations: [
            .moveNode(.init(nodeID: "deep1", newParentID: nil, pageID: nil)),
            .moveNode(.init(nodeID: "frm01", newParentID: "deep1", pageID: nil)),
        ]))).broadcast
        try a.submit(.remote(moved, from: Self.bo))
        try b.submit(.remote(deleted, from: Self.ana))

        let undone = try a.submit(.undo)

        #expect(a.document.parents["deep1"] == "frm01" || !undone.kept.isEmpty || !undone.unrestored.isEmpty)
    }
}
