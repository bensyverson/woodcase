//
//  CRDTRetypeTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A type change replicates as a replacement of the node under its own id: the old
/// node's delete and the new node's create (issue z3B2wU; CRDTArchitecture.md ▸ Replacing
/// a node under its own id). Concurrent edits follow the delete-versus-edit rule, and a
/// child placed under a node that became a leaf sits at the root.
@MainActor
struct CRDTRetypeTests {
    private let peerA = PeerID(rawValue: "aaa")
    private let peerB = PeerID(rawValue: "bbb")
    private let peerC = PeerID(rawValue: "ccc")

    /// `f1 > [r0, r1]`, empty frame `g` declaring `[]`, and `loose` at the root.
    private func makeDoc() -> PenDocument {
        let r0 = PenNode(id: "r0", common: PenNodeCommon(name: "Zero"), kind: .rectangle(PenNode.RectangleData()))
        let r1 = PenNode(id: "r1", common: PenNodeCommon(name: "One"), kind: .rectangle(PenNode.RectangleData()))
        return PenDocument(children: [
            PenNode(id: "f1", common: PenNodeCommon(name: "Frame"), kind: .frame(PenNode.FrameData(children: [r0, r1]))),
            PenNode(id: "g", common: PenNodeCommon(name: "G"), kind: .frame(PenNode.FrameData(children: []))),
            PenNode(id: "loose", common: PenNodeCommon(name: "Loose"), kind: .rectangle(PenNode.RectangleData())),
        ])
    }

    private func replica(_ peer: PeerID) -> EditableDocument {
        EditableDocument(from: makeDoc(), peerID: peer)
    }

    private func retype(_ id: String, _ kind: PenNode.Kind) -> EditOperation {
        .updateKind(EditOperation.UpdateKind(nodeID: id, kind: kind))
    }

    private func rename(_ id: String, _ name: String) -> EditOperation {
        .setProperties(EditOperation.SetProperties(nodeID: id, properties: ["common.name": .string(name)]))
    }

    private static let kid = PenNode(id: "kid", common: PenNodeCommon(name: "Kid"), kind: .rectangle(PenNode.RectangleData()))

    /// Advances a replica's Lamport clock by making `count` writes to a node no test reads.
    private func tick(_ doc: EditableDocument, _ count: Int) throws -> [CRDTOperation] {
        var ops: [CRDTOperation] = []
        for i in 0 ..< count {
            ops += try doc.applyLocal(rename("loose", "\(doc.crdtDocument!.peerID.rawValue)\(i)"))
        }
        return ops
    }

    private func isGroup(_ node: PenNode?) -> Bool {
        if case .group? = node?.kind {
            true
        } else {
            false
        }
    }

    private func expectConverged(_ docs: [EditableDocument], sourceLocation: SourceLocation = #_sourceLocation) {
        guard let first = docs.first else { return }
        for doc in docs.dropFirst() {
            #expect(doc.materialize() == first.materialize(), sourceLocation: sourceLocation)
            #expect(doc.nodes == first.nodes, sourceLocation: sourceLocation)
            #expect(doc.parents == first.parents, sourceLocation: sourceLocation)
            #expect(doc.children == first.children, sourceLocation: sourceLocation)
            #expect(doc.rootIDs(onPage: doc.firstPageID) == first.rootIDs(onPage: first.firstPageID), sourceLocation: sourceLocation)
        }
    }

    // MARK: - A lone retype

    @Test("a frame retyped to a group keeps its children, at its place, on every peer")
    func retypeKeepsChildrenAndPlace() throws {
        let a = replica(peerA), b = replica(peerB)

        try b.applyRemote(a.applyLocal(retype("f1", .group(PenNode.GroupData()))))

        #expect(isGroup(b.nodes["f1"]))
        #expect(b.children["f1"] == ["r0", "r1"])
        #expect(b.rootIDs(onPage: b.firstPageID) == ["f1", "g", "loose"])
        #expect(b.nodes["f1"]?.common.name == "Frame")
        expectConverged([a, b])
    }

    @Test("a retype and a retype back converge, and a peer joining from the log does too")
    func retypeAndBackConverges() throws {
        let a = replica(peerA), b = replica(peerB), fresh = replica(peerC)

        let there = try a.applyLocal(retype("f1", .group(PenNode.GroupData())))
        let back = try a.applyLocal(retype("f1", .frame(PenNode.FrameData())))
        b.applyRemote(there + back)
        fresh.applyRemote((there + back).reversed())

        #expect(b.nodes["f1"]?.kind.typeName == "frame")
        #expect(fresh.crdtDocument?.heldOperations.isEmpty == true)
        expectConverged([a, b, fresh])
    }

    @Test("a replace that changes the type converges, with the replacement's children")
    func replaceChangingTypeConverges() throws {
        let a = replica(peerA), b = replica(peerB)
        let child = PenNode(id: "c1", common: PenNodeCommon(name: "C"), kind: .ellipse(PenNode.EllipseData()))
        let replace = EditOperation.replaceSubtree(EditOperation.ReplaceSubtree(node: PenNode(
            id: "r1", common: PenNodeCommon(name: "Now a frame"), kind: .frame(PenNode.FrameData(children: [child]))
        )))

        try b.applyRemote(a.applyLocal(replace))

        #expect(b.nodes["r1"]?.kind.typeName == "frame")
        #expect(b.children["r1"] == ["c1"])
        #expect(b.children["f1"] == ["r0", "r1"])
        expectConverged([a, b])
    }

    // MARK: - Concurrent edits

    @Test("a rename older than a concurrent retype loses to it on every peer")
    func olderRenameLosesToRetype() throws {
        let a = replica(peerA), b = replica(peerB)
        let renamed = try b.applyLocal(rename("f1", "Old"))
        let retyped = try tick(a, 5) + a.applyLocal(retype("f1", .group(PenNode.GroupData())))

        a.applyRemote(renamed)
        b.applyRemote(retyped)

        #expect(isGroup(a.nodes["f1"]))
        #expect(a.nodes["f1"]?.common.name == "Frame")
        expectConverged([a, b])
    }

    @Test("a rename newer than a concurrent retype lands on the new node on every peer")
    func newerRenameSurvivesRetype() throws {
        let a = replica(peerA), b = replica(peerB)
        let retyped = try a.applyLocal(retype("f1", .group(PenNode.GroupData())))
        let renamed = try tick(b, 5) + b.applyLocal(rename("f1", "New"))

        a.applyRemote(renamed)
        b.applyRemote(retyped)

        #expect(isGroup(b.nodes["f1"]))
        #expect(b.nodes["f1"]?.common.name == "New")
        expectConverged([a, b])
    }

    @Test(
        "a child inserted into a frame a peer concurrently retyped to a leaf sits at the root on every peer",
        arguments: [0, 5]
    )
    func insertIntoRetypedLeafGoesToRoot(insertTicks: Int) throws {
        let a = replica(peerA), b = replica(peerB)
        let retyped = try a.applyLocal(retype("g", .rectangle(PenNode.RectangleData())))
        let inserted = try tick(b, insertTicks) + b.applyLocal(.insertNode(EditOperation.InsertNode(
            node: Self.kid, parentID: "g", index: 0, pageID: nil
        )))

        a.applyRemote(inserted)
        b.applyRemote(retyped)

        for doc in [a, b] {
            #expect(doc.nodes["g"]?.kind.typeName == "rectangle")
            #expect(doc.parents["kid"] == nil)
            #expect(doc.rootIDs(onPage: doc.firstPageID).contains("kid"))
            #expect(doc.children["g"] == nil)
        }
        expectConverged([a, b])
    }

    @Test("a child inserted into a frame a peer concurrently retyped to a group stays in it on every peer")
    func insertIntoRetypedGroupStays() throws {
        let a = replica(peerA), b = replica(peerB)
        let retyped = try a.applyLocal(retype("g", .group(PenNode.GroupData())))
        let inserted = try b.applyLocal(.insertNode(EditOperation.InsertNode(node: Self.kid, parentID: "g", index: 0, pageID: nil)))

        a.applyRemote(inserted)
        b.applyRemote(retyped)

        #expect(isGroup(a.nodes["g"]))
        #expect(a.children["g"] == ["kid"])
        expectConverged([a, b])
    }
}
