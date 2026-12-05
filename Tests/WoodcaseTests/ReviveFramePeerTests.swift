//
//  ReviveFramePeerTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A local edit that brings a container back — an undone delete, a retype — takes back
/// the children peers put in it while it was gone, as every other replica does.
@MainActor
struct ReviveFramePeerTests {
    private static let source = #"""
    {"version":"2.26","children":[
     {"type":"frame","id":"frm01","name":"One","width":10,"height":10,"children":[
      {"type":"frame","id":"deep1","width":5,"height":5,"children":[]}]},
     {"type":"frame","id":"frm02","name":"Two","width":10,"height":10,"children":[
      {"type":"rectangle","id":"rec01","width":1,"height":1}]},
     {"type":"frame","id":"empty","name":"Empty","width":10,"height":10}]}
    """#

    private static let ana = Author(name: "ana", peerID: PeerID(rawValue: "aaa"))
    private static let bo = Author(name: "bo", peerID: PeerID(rawValue: "bbb"))

    private static func seed() throws -> PenDocument {
        try PenParser.parse(Data(source.utf8))
    }

    private static func replica(_ author: Author) throws -> EditableDocument {
        try EditableDocument(from: seed(), peerID: author.peerID)
    }

    private static func session(_ author: Author) throws -> DocumentSession {
        try DocumentSession(document: seed(), author: author, file: nil, collaborative: true)
    }

    private static func bytes(_ document: EditableDocument) throws -> String {
        try #require(String(data: PenParser.encodeForFile(document.materialize()), encoding: .utf8))
    }

    private static func rectangle(_ id: String) -> PenNode {
        PenNode(id: id, common: PenNodeCommon(name: id), kind: .rectangle(PenNode.RectangleData()))
    }

    private static func insert(_ id: String, into parentID: String?) -> EditOperation {
        .insertNode(.init(node: rectangle(id), parentID: parentID, pageID: nil))
    }

    private static func delete(_ id: String) -> EditOperation {
        .deleteNode(.init(nodeID: id))
    }

    /// Ana deletes a frame while Bo makes an edit, and the two sync.
    private static func crossed(
        _ doomed: String, with edit: EditOperation
    ) throws -> (ana: DocumentSession, bo: DocumentSession) {
        let a = try session(ana)
        let b = try session(bo)
        let deleted = try a.submit(.local(LocalEdit(operations: [delete(doomed)]))).broadcast
        let edited = try b.submit(.local(LocalEdit(operations: [edit]))).broadcast
        try a.submit(.remote(edited, from: bo))
        try b.submit(.remote(deleted, from: ana))
        return (a, b)
    }

    private static func expectAgreement(_ a: EditableDocument, _ b: EditableDocument) throws {
        #expect(a.parents == b.parents)
        #expect(a.children == b.children)
        #expect(a.pages[0].rootIDs == b.pages[0].rootIDs)
        #expect(try bytes(a) == bytes(b))
        #expect(a.documentRevision == b.documentRevision)
    }

    @Test("Undoing a delete brings a concurrently inserted child back on every replica")
    func reviveResettlesOrphans() throws {
        let a = try Self.replica(Self.ana)
        let b = try Self.replica(Self.bo)
        let delete = try a.applyLocal(Self.delete("frm01"))
        let insert = try b.applyLocal(Self.insert("new01", into: "frm01"))
        a.applyRemote(insert)
        b.applyRemote(delete)
        try Self.expectAgreement(a, b)
        let node = PenNode(id: "frm01", common: PenNodeCommon(name: "Back"), kind: .frame(PenNode.FrameData(children: [])))
        let revive = try a.applyLocal(.insertNode(.init(node: node, parentID: nil, index: 0, pageID: nil)))
        b.applyRemote(revive)

        #expect(a.parents["new01"] == "frm01")
        try Self.expectAgreement(a, b)
    }

    @Test(
        "An undone delete takes back what a peer put anywhere in the subtree",
        arguments: ["frm01", "deep1"]
    )
    func undoneDelete(target: String) throws {
        let (a, b) = try Self.crossed("frm01", with: Self.insert("new01", into: target))

        let revived = try a.submit(.undo)
        try b.submit(.remote(revived.broadcast, from: Self.ana))

        #expect(a.document.parents["new01"] == target)
        try Self.expectAgreement(a.document, b.document)
        #expect(revived.invalidation.nodes.isSuperset(of: ["new01", target]))
    }

    @Test("An undone delete takes back a node a peer moved into the subtree")
    func undoneDeleteTakesBackAMove() throws {
        let (a, b) = try Self.crossed("frm01", with: .moveNode(.init(nodeID: "rec01", newParentID: "frm01", pageID: nil)))

        try b.submit(.remote(a.submit(.undo).broadcast, from: Self.ana))

        #expect(a.document.parents["rec01"] == "frm01")
        try Self.expectAgreement(a.document, b.document)
    }

    @Test("Redoing a delete leaves a peer's child, which the delete never covered")
    func redoKeepsThePeersChild() throws {
        let (a, b) = try Self.crossed("frm01", with: Self.insert("new01", into: "frm01"))
        try b.submit(.remote(a.submit(.undo).broadcast, from: Self.ana))

        let redone = try a.submit(.redo)
        try b.submit(.remote(redone.broadcast, from: Self.ana))

        #expect(redone.kept.map(\.author) == [Self.bo])
        #expect(a.document.nodes["new01"] != nil)
        #expect(a.document.nodes["frm01"] != nil)
        try Self.expectAgreement(a.document, b.document)
    }

    @Test("A retype back to a frame takes back a child a peer put in it meanwhile")
    func retypeBackToFrame() throws {
        let a = try Self.replica(Self.ana)
        let b = try Self.replica(Self.bo)
        let away = try a.applyLocal(.updateKind(.init(nodeID: "empty", kind: .rectangle(PenNode.RectangleData()))))
        let insert = try b.applyLocal(Self.insert("new01", into: "empty"))
        a.applyRemote(insert)
        b.applyRemote(away)
        try Self.expectAgreement(a, b)

        let back = try a.applyLocal(.updateKind(.init(nodeID: "empty", kind: .frame(PenNode.FrameData()))))
        b.applyRemote(back)

        #expect(a.parents["new01"] == "empty")
        try Self.expectAgreement(a, b)
    }

    @Test("Redoing a retype to a leaf keeps the frame a peer's child came back to")
    func redoOfRetypeKeepsThePeersChild() throws {
        let (a, b) = try Self.crossedRetype()
        try b.submit(.remote(a.submit(.undo).broadcast, from: Self.ana))
        #expect(a.document.parents["new01"] == "empty")

        let redone = try a.submit(.redo)
        try b.submit(.remote(redone.broadcast, from: Self.ana))

        #expect(redone.kept.map(\.author) == [Self.bo])
        #expect(a.document.parents["new01"] == "empty")
        try Self.expectAgreement(a.document, b.document)
    }

    @Test("Undoing a retype to a frame leaves a frame a peer has inserted into since")
    func undoOfRetypeKeepsALaterChild() throws {
        let a = try Self.session(Self.ana)
        let b = try Self.session(Self.bo)
        try b.submit(.remote(a.submit(.local(LocalEdit(operations: [
            .updateKind(.init(nodeID: "rec01", kind: .frame(PenNode.FrameData()))),
        ]))).broadcast, from: Self.ana))
        try a.submit(.remote(b.submit(.local(LocalEdit(operations: [Self.insert("new01", into: "rec01")]))).broadcast, from: Self.bo))

        let undone = try a.submit(.undo)
        try b.submit(.remote(undone.broadcast, from: Self.ana))

        #expect(undone.kept.map(\.author) == [Self.bo])
        #expect(a.document.parents["new01"] == "rec01")
        try Self.expectAgreement(a.document, b.document)
    }

    /// Ana retypes an empty frame to a rectangle while Bo inserts into it, and the two sync.
    private static func crossedRetype() throws -> (ana: DocumentSession, bo: DocumentSession) {
        let a = try session(ana)
        let b = try session(bo)
        let away = try a.submit(.local(LocalEdit(operations: [
            .updateKind(.init(nodeID: "empty", kind: .rectangle(PenNode.RectangleData()))),
        ]))).broadcast
        let inserted = try b.submit(.local(LocalEdit(operations: [insert("new01", into: "empty")]))).broadcast
        try a.submit(.remote(inserted, from: bo))
        try b.submit(.remote(away, from: ana))
        return (a, b)
    }

    @Test("A log with the revival replays into a fresh replica")
    func replay() throws {
        let a = try Self.replica(Self.ana)
        let b = try Self.replica(Self.bo)
        let delete = try a.applyLocal(Self.delete("frm01"))
        let insert = try b.applyLocal(Self.insert("new01", into: "frm01"))
        a.applyRemote(insert)
        let node = PenNode(id: "frm01", common: PenNodeCommon(), kind: .frame(PenNode.FrameData(children: [Self.rectangle("kid01")])))
        let revive = try a.applyLocal(.insertNode(.init(node: node, parentID: "frm02", index: 0, pageID: nil)))

        let fresh = try Self.replica(Author(name: "cy", peerID: PeerID(rawValue: "ccc")))
        fresh.applyRemote(Array((delete + insert + revive).reversed()))

        try Self.expectAgreement(a, fresh)
    }
}
