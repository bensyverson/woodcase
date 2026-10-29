//
//  CollaborativeDeclaredChildrenTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Whether a container declares an empty child list — `"children": []` or no key — is
/// replicated state: two collaborative sessions that have seen the same operations write
/// the same bytes, however the declaration came about (issues mjLkmr and 0Iml6i).
struct CollaborativeDeclaredChildrenTests {
    private let ana = Author(name: "ana", peerID: PeerID(rawValue: "peer-ana"))
    private let bo = Author(name: "bo", peerID: PeerID(rawValue: "peer-bo"))
    private let claude = Author(name: "claude", peerID: PeerID(rawValue: "peer-claude"))

    /// Frame `e` declaring nothing, frame `g` declaring `"children": []`, rectangle `n`,
    /// all top-level.
    private static let board = PenDocument(children: [
        PenNode(id: "e", common: PenNodeCommon(name: "E"), kind: .frame(PenNode.FrameData())),
        PenNode(id: "g", common: PenNodeCommon(name: "G"), kind: .frame(PenNode.FrameData(children: []))),
        PenNode(id: "n", common: PenNodeCommon(name: "N"), kind: .rectangle(PenNode.RectangleData())),
    ])

    private static func newFrame(_ children: [PenNode]?) -> EditOperation {
        .insertNode(EditOperation.InsertNode(node: PenNode(
            id: "new", common: PenNodeCommon(name: "New"), kind: .frame(PenNode.FrameData(children: children))
        )))
    }

    private static func move(_ nodeID: String, into parentID: String?) -> EditOperation {
        .moveNode(EditOperation.MoveNode(nodeID: nodeID, newParentID: parentID, index: 0))
    }

    private func session(_ author: Author, merges: Bool = false) -> DocumentSession {
        DocumentSession(document: Self.board, author: author, collaborative: true, merger: merges ? ThreeWayMerger() : nil)
    }

    /// The board with `edits` applied outside any session, as an agent would write it.
    private static func file(_ edits: [EditOperation]) throws -> PenDocument {
        let copy = EditableDocument(from: board)
        for edit in edits {
            try copy.apply(edit)
        }
        return copy.materialize()
    }

    private static func bytes(_ session: DocumentSession) throws -> String {
        try String(decoding: PenParser.encodeForFile(session.document.materialize()), as: UTF8.self)
    }

    // MARK: - mjLkmr: an insert's declaration

    @Test("a locally inserted frame's declared empty child list reaches a peer")
    func localInsertCarriesDeclaration() throws {
        let a = session(ana)
        let b = session(bo)

        let change = try a.submit(.local(LocalEdit(operations: [Self.newFrame([])])))
        try b.submit(.remote(change.broadcast, from: ana))

        #expect(a.document.children["new"] == [])
        #expect(b.document.children["new"] == [])
        #expect(try Self.bytes(a) == Self.bytes(b))
    }

    @Test("a declared empty frame nested in an insert reaches a peer")
    func nestedInsertCarriesDeclaration() throws {
        let a = session(ana)
        let b = session(bo)
        let inner = PenNode(id: "inner", common: PenNodeCommon(), kind: .group(PenNode.GroupData(children: [])))
        let outer = PenNode(id: "outer", common: PenNodeCommon(), kind: .frame(PenNode.FrameData(children: [inner])))

        let change = try a.submit(.local(LocalEdit(operations: [
            .insertNode(EditOperation.InsertNode(node: outer)),
        ])))
        try b.submit(.remote(change.broadcast, from: ana))

        #expect(b.document.children["inner"] == [])
        #expect(try Self.bytes(a) == Self.bytes(b))
    }

    @Test("a declared empty frame a file merge inserts reaches a peer")
    func mergedInsertCarriesDeclaration() throws {
        let a = session(ana, merges: true)
        let b = session(bo)

        let change = try a.submit(.file(Self.file([Self.newFrame([])]), author: claude))
        try b.submit(.remote(change.broadcast, from: ana))

        #expect(a.document.children["new"] == [])
        #expect(try Self.bytes(a) == Self.bytes(b))
    }

    // MARK: - 0Iml6i: a declaration a merge derives

    @Test("a file merge that loses a move into an empty frame converges on every peer")
    func lostMoveIntoEmptyFrameConverges() throws {
        let a = session(ana, merges: true)
        let b = session(bo)

        let moved = try a.submit(.local(LocalEdit(operations: [Self.move("n", into: "g")])))
        let merged = try a.submit(.file(Self.file([Self.move("n", into: "e")]), author: claude))
        try b.submit(.remote(moved.broadcast + merged.broadcast, from: ana))

        #expect(a.document.parents["n"] == "g")
        #expect(b.document.parents["n"] == "g")
        #expect(try Self.bytes(a) == Self.bytes(b))
    }

    // MARK: - The declaration as an edit of its own

    @Test("emptyChildren on an updateKind reaches a peer, both ways")
    func updateKindDeclarationReplicates() throws {
        let a = session(ana)
        let b = session(bo)
        let declare = EditOperation.updateKind(EditOperation.UpdateKind(
            nodeID: "e", kind: .frame(PenNode.FrameData()), emptyChildren: .declared
        ))
        let drop = EditOperation.updateKind(EditOperation.UpdateKind(
            nodeID: "g", kind: .frame(PenNode.FrameData()), emptyChildren: .absent
        ))

        let change = try a.submit(.local(LocalEdit(operations: [declare, drop])))
        try b.submit(.remote(change.broadcast, from: ana))

        #expect(b.document.children["e"] == [])
        #expect(b.document.children["g"] == nil)
        #expect(try Self.bytes(a) == Self.bytes(b))
    }

    @Test("a declared empty frame retyped to a leaf and back declares nothing on either peer")
    func retypeThroughLeafDropsDeclaration() throws {
        let a = session(ana)
        let b = session(bo)
        let toLeaf = EditOperation.updateKind(EditOperation.UpdateKind(
            nodeID: "g", kind: .rectangle(PenNode.RectangleData())
        ))
        let toFrame = EditOperation.updateKind(EditOperation.UpdateKind(
            nodeID: "g", kind: .frame(PenNode.FrameData())
        ))

        let change = try a.submit(.local(LocalEdit(operations: [toLeaf, toFrame])))
        try b.submit(.remote(change.broadcast, from: ana))

        #expect(a.document.children["g"] == nil)
        #expect(b.document.children["g"] == nil)
        #expect(try Self.bytes(a) == Self.bytes(b))
    }

    // MARK: - Concurrent declarations

    @Test("a newer undeclare outlives a concurrent move in and out again, on both peers")
    func newerUndeclareBeatsConcurrentArrival() throws {
        let a = session(ana)
        let b = session(bo)
        // Renames first, so A's undeclare is newer than every one of B's moves.
        let renames = (0 ..< 10).map { index in
            EditOperation.setProperties(EditOperation.SetProperties(
                nodeID: "e", properties: ["common.name": .string("E\(index)")]
            ))
        }
        let drop = EditOperation.updateKind(EditOperation.UpdateKind(
            nodeID: "g", kind: .frame(PenNode.FrameData()), emptyChildren: .absent
        ))

        let fromA = try a.submit(.local(LocalEdit(operations: renames + [drop])))
        let inB = try b.submit(.local(LocalEdit(operations: [Self.move("n", into: "g")])))
        let outB = try b.submit(.local(LocalEdit(operations: [Self.move("n", into: nil)])))
        try a.submit(.remote(inB.broadcast + outB.broadcast, from: bo))
        try b.submit(.remote(fromA.broadcast, from: ana))

        #expect(a.document.children["g"] == nil)
        #expect(b.document.children["g"] == nil)
        #expect(try Self.bytes(a) == Self.bytes(b))
    }

    @Test("a local move that empties a frame a newer undeclare reached drops its key")
    func localMoveOutAfterNewerUndeclare() throws {
        let a = session(ana)
        let b = session(bo)
        let renames = (0 ..< 10).map { index in
            EditOperation.setProperties(EditOperation.SetProperties(
                nodeID: "e", properties: ["common.name": .string("E\(index)")]
            ))
        }
        let drop = EditOperation.updateKind(EditOperation.UpdateKind(
            nodeID: "g", kind: .frame(PenNode.FrameData()), emptyChildren: .absent
        ))

        // A undeclares the empty frame while B, concurrently, moves `n` into it.
        let fromA = try a.submit(.local(LocalEdit(operations: renames + [drop])))
        let inB = try b.submit(.local(LocalEdit(operations: [Self.move("n", into: "g")])))
        // B has `n` in the frame when A's newer undeclare lands, then moves it out.
        try b.submit(.remote(fromA.broadcast, from: ana))
        let outB = try b.submit(.local(LocalEdit(operations: [Self.move("n", into: nil)])))
        try a.submit(.remote(inB.broadcast + outB.broadcast, from: bo))

        #expect(b.document.children["g"] == nil)
        #expect(a.document.children["g"] == nil)
        #expect(try Self.bytes(a) == Self.bytes(b))
    }

    // MARK: - Replacing a subtree

    private static func replace(_ nodeID: String, children: [PenNode]?) -> EditOperation {
        .replaceSubtree(EditOperation.ReplaceSubtree(node: PenNode(
            id: nodeID, common: PenNodeCommon(name: "Replaced"), kind: .frame(PenNode.FrameData(children: children))
        )))
    }

    @Test(
        "a replace that changes an empty container's declaration converges on both peers",
        arguments: [
            ("g", nil), // declared `[]`, replaced by a frame with no key
            ("e", []), // no key, replaced by a frame declaring `[]`
        ] as [(String, [PenNode]?)]
    )
    func replaceChangingDeclarationConverges(nodeID: String, children: [PenNode]?) throws {
        let a = session(ana)
        let b = session(bo)

        let change = try a.submit(.local(LocalEdit(operations: [Self.replace(nodeID, children: children)])))
        try b.submit(.remote(change.broadcast, from: ana))

        #expect(a.document.children[nodeID] == b.document.children[nodeID])
        #expect(try Self.bytes(a) == Self.bytes(b))
    }

    @Test("a replace that empties a container holding a child converges on both peers, either declaration")
    func replaceEmptyingContainerConverges() throws {
        for children in [nil, []] as [[PenNode]?] {
            let a = session(ana)
            let b = session(bo)
            let moved = try a.submit(.local(LocalEdit(operations: [Self.move("n", into: "e")])))
            try b.submit(.remote(moved.broadcast, from: ana))

            let change = try a.submit(.local(LocalEdit(operations: [Self.replace("e", children: children)])))
            try b.submit(.remote(change.broadcast, from: ana))

            #expect(a.document.children["e"] == b.document.children["e"], "\(String(describing: children))")
            #expect(try Self.bytes(a) == Self.bytes(b), "\(String(describing: children))")
        }
    }

    // MARK: - A kind write concurrent with an insert

    private static let kid = PenNode(id: "kid", common: PenNodeCommon(name: "Kid"), kind: .rectangle(PenNode.RectangleData()))

    /// A's kind write to `g` and B's concurrent insert of `kid` into it, each delivered to
    /// the other.
    private func exchange(_ kind: PenNode.Kind) throws -> (DocumentSession, DocumentSession) {
        let a = session(ana)
        let b = session(bo)
        let write = EditOperation.updateKind(EditOperation.UpdateKind(nodeID: "g", kind: kind))
        let insert = EditOperation.insertNode(EditOperation.InsertNode(node: Self.kid, parentID: "g", index: 0))

        let fromA = try a.submit(.local(LocalEdit(operations: [write])))
        let fromB = try b.submit(.local(LocalEdit(operations: [insert])))
        try a.submit(.remote(fromB.broadcast, from: bo))
        try b.submit(.remote(fromA.broadcast, from: ana))
        return (a, b)
    }

    @Test("a kind write to a declared empty frame, concurrent with a child's insert into it, converges")
    func kindWriteConcurrentWithInsertConverges() throws {
        let (a, b) = try exchange(.frame(PenNode.FrameData(width: .fixed(40))))

        #expect(a.document.children["g"] == ["kid"])
        #expect(b.document.children["g"] == ["kid"])
        #expect(try Self.bytes(a) == Self.bytes(b))
    }

    @Test(
        "a retype of a declared empty frame, concurrent with a child's insert into it, converges",
        arguments: [
            PenNode.Kind.rectangle(PenNode.RectangleData()),
            PenNode.Kind.group(PenNode.GroupData()),
        ]
    )
    func retypeConcurrentWithInsertConverges(kind: PenNode.Kind) throws {
        let (a, b) = try exchange(kind)
        let bytesA = try Self.bytes(a), bytesB = try Self.bytes(b)

        withKnownIssue("A type change does not replicate: its kind.type write carries no value, and a peer ignores it") {
            #expect(bytesA == bytesB)
        }
    }

    @Test("a lone retype of a container reaches a peer", arguments: ["e", "g"])
    func loneRetypeReplicates(nodeID: String) throws {
        let a = session(ana)
        let b = session(bo)
        let retype = EditOperation.updateKind(EditOperation.UpdateKind(nodeID: nodeID, kind: .group(PenNode.GroupData())))

        let change = try a.submit(.local(LocalEdit(operations: [retype])))
        try b.submit(.remote(change.broadcast, from: ana))
        let isGroup = if case .group? = b.document.node(id: nodeID)?.kind { true } else { false }
        let bytesA = try Self.bytes(a), bytesB = try Self.bytes(b)

        withKnownIssue("A type change does not replicate: its kind.type write carries no value, and a peer ignores it") {
            #expect(isGroup)
            #expect(bytesA == bytesB)
        }
    }
}
