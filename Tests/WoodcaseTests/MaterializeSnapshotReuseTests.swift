//
//  MaterializeSnapshotReuseTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// `EditableDocument.materializeSnapshot(overlaying:)` hands back the same tree values for
/// every top-level node no edit has touched since the snapshot before (leaf `vPzUsY`), so
/// comparing them short-circuits; and every snapshot still equals a from-scratch
/// ``EditableDocument/materialize()`` after every kind of edit.
@MainActor
struct MaterializeSnapshotReuseTests {
    /// Whether two nodes hold the same box for their kind, so `==` walks nothing beneath.
    private static func sharesStorage(_ lhs: PenNode, _ rhs: PenNode) -> Bool {
        switch (lhs.storage, rhs.storage) {
        case let (.container(left), .container(right)): left === right
        case let (.leaf(left), .leaf(right)): PenNode.Kind.sameBox(left, right)
        default: false
        }
    }

    /// The top-level containers of two snapshots that share storage, by id.
    ///
    /// A top-level node without children keeps its kind inline, in the box the store
    /// holds, so it is shared by any rebuild; only containers tell.
    private static func shared(_ before: PenDocument, _ after: PenDocument) -> Set<String> {
        let old = Dictionary(before.firstPageChildren.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return Set(after.firstPageChildren.compactMap { node in
            guard case .container = node.storage else { return nil }
            return old[node.id].flatMap { sharesStorage($0, node) ? node.id : nil }
        })
    }

    /// The top-level containers of a snapshot, by id.
    private static func containers(_ document: PenDocument) -> Set<String> {
        Set(document.firstPageChildren.compactMap { node in
            guard case .container = node.storage else { return nil }
            return node.id
        })
    }

    private static func fixture() throws -> PenDocument {
        try PenParser.parse(StructuralLayoutFixture.json)
    }

    /// Takes a snapshot and checks it against a from-scratch build.
    private func snapshot(
        _ document: EditableDocument, after label: String, sourceLocation: SourceLocation = #_sourceLocation
    ) async -> PenDocument {
        let snapshot = await document.materializeSnapshot()
        #expect(snapshot == document.materialize(), "the snapshot differs from a fresh build after \(label)", sourceLocation: sourceLocation)
        return snapshot
    }

    @Test("An edit to one board leaves every other board's tree shared with the snapshot before")
    func untouchedBoardsAreShared() async throws {
        let document = try EditableDocument(from: Self.fixture())
        let before = await snapshot(document, after: "loading")
        try document.apply(.insertNode(EditOperation.InsertNode(
            node: StructuralLayoutFixture.text("b1Row4", "B1 row four"), parentID: "b1List", index: 1, pageID: nil
        )))
        let after = await snapshot(document, after: "an insert")
        #expect(Self.shared(before, after) == Self.containers(after).subtracting(["B1"]))
    }

    @Test("A snapshot with nothing edited shares every board")
    func unchangedDocumentSharesEverything() async throws {
        let document = try EditableDocument(from: Self.fixture())
        let before = await snapshot(document, after: "loading")
        let after = await snapshot(document, after: "nothing")
        #expect(Self.shared(before, after) == Self.containers(after))
    }

    @Test("Every local edit, and its undo, leaves a snapshot equal to a fresh build")
    func localEditsMatchAFreshBuild() async throws {
        let document = try EditableDocument(from: Self.fixture())
        var last = await snapshot(document, after: "loading")
        let edits: [(String, EditOperation, Set<String>)] = [
            ("a property edit", .setProperties(EditOperation.SetProperties(
                nodeID: "b2Title", properties: ["kind.content": .string("Retitled")]
            )), ["B2"]),
            ("a delete", .deleteNode(EditOperation.DeleteNode(nodeID: "b1Row1")), ["B1"]),
            ("a move between boards", .moveNode(EditOperation.MoveNode(nodeID: "b1Row2", newParentID: "b4List", index: 0, pageID: nil)), ["B1", "B4"]),
            ("a move to the top level", .moveNode(EditOperation.MoveNode(nodeID: "b1Row3", newParentID: nil, index: 2, pageID: nil)), ["B1", "b1Row3"]),
            ("a move back into a board", .moveNode(EditOperation.MoveNode(nodeID: "b1Row3", newParentID: "B2", index: 1, pageID: nil)), ["B2", "b1Row3"]),
            ("a new board", .insertNode(EditOperation.InsertNode(
                node: PenNode(
                    id: "B6", common: PenNodeCommon(x: .literal(3000), y: .literal(0)),
                    kind: .frame(PenNode.FrameData(layout: .vertical, children: [StructuralLayoutFixture.text("b6Title", "B6")]))
                ),
                parentID: nil, index: 3, pageID: nil
            )), ["B6"]),
            ("a deleted board", .deleteNode(EditOperation.DeleteNode(nodeID: "B4")), ["B4"]),
            ("an override on a top-level instance", .overrideDescendant(EditOperation.OverrideDescendant(
                refNodeID: "R5", descendantID: "cardBodyText", properties: ["content": .string("R5 body")]
            )), ["R5"]),
            ("an insert into a component", .insertNode(EditOperation.InsertNode(
                node: StructuralLayoutFixture.text("cardFooter", "Card footer"), parentID: "Card", pageID: nil
            )), ["Card"]),
            ("a detach", .detachRef(EditOperation.DetachRef(refNodeID: "b2Card")), ["B2"]),
        ]
        for (label, edit, touched) in edits {
            let inverse = try document.prepareInverse(of: edit)
            try document.apply(edit)
            let edited = await snapshot(document, after: label)
            let untouched = Self.containers(edited).intersection(Self.containers(last)).subtracting(touched)
            #expect(Self.shared(last, edited) == untouched, "after \(label)")
            for undo in inverse {
                try document.apply(undo)
            }
            _ = await snapshot(document, after: "the undo of \(label)")
            try document.apply(edit)
            last = await snapshot(document, after: "the redo of \(label)")
        }
    }

    @Test("A collaborator's batch leaves a snapshot equal to a fresh build, sharing the boards it missed")
    func remoteBatchMatchesAFreshBuild() async throws {
        let source = try Self.fixture()
        let document = EditableDocument(from: source, peerID: PeerID(rawValue: "peer-ana"))
        let peer = SessionTestPeer(Author(name: "claude", peerID: PeerID(rawValue: "peer-claude")), document: source)
        let before = await snapshot(document, after: "loading")
        var batch: [CRDTOperation] = []
        try batch += peer.edit(.insertNode(EditOperation.InsertNode(
            node: StructuralLayoutFixture.text("b1Row4", "B1 row four"), parentID: "b1List", index: 0, pageID: nil
        )))
        try batch += peer.edit(.moveNode(EditOperation.MoveNode(nodeID: "b1Row2", newParentID: "b4List", index: 1, pageID: nil)))
        try batch += peer.edit(.setProperties(EditOperation.SetProperties(
            nodeID: "b3Title", properties: ["kind.content": .string("Remote title")]
        )))
        document.applyRemote(batch)
        let after = await snapshot(document, after: "a remote batch")
        #expect(Self.shared(before, after) == Self.containers(after).subtracting(["B1", "B3", "B4"]))

        try document.applyRemote(peer.edit(.moveNode(EditOperation.MoveNode(nodeID: "b1Title", newParentID: nil, pageID: nil))))
        _ = await snapshot(document, after: "a remote move to the top level")
        try document.applyRemote(peer.edit(.deleteNode(EditOperation.DeleteNode(nodeID: "B2"))))
        _ = await snapshot(document, after: "a remote delete of a board")
    }

    @Test("A whole-document reconciliation forgets every kept tree")
    func wholeReconciliationForgetsEverything() async throws {
        let document = try EditableDocument(from: Self.fixture())
        let before = await snapshot(document, after: "loading")
        document.reconcileChildrenWithParents()
        let after = await snapshot(document, after: "a whole reconciliation")
        #expect(Self.shared(before, after).isEmpty)
    }

    @Test("An overlaid board is built with the overlay and never kept")
    func overlaidBoardIsNotKept() async throws {
        let document = try EditableDocument(from: Self.fixture())
        let before = await snapshot(document, after: "loading")
        let overlay = try document.previewNodes(for: [.setProperties(EditOperation.SetProperties(
            nodeID: "b1Row2", properties: ["kind.content": .string("Previewed")]
        ))])
        let previewed = await document.materializeSnapshot(overlaying: overlay)
        #expect(previewed != document.materialize())
        #expect(Self.shared(before, previewed) == Self.containers(previewed).subtracting(["B1"]))
        let after = await snapshot(document, after: "a preview")
        #expect(Self.shared(before, after) == Self.containers(after))
    }

    @Test("A board edited while a snapshot builds is not kept from that build")
    func editDuringBuildIsNotKept() throws {
        let document = try EditableDocument(from: Self.fixture())
        let plan = document.beginSnapshot()
        try document.apply(.setProperties(EditOperation.SetProperties(
            nodeID: "b1Row2", properties: ["kind.content": .string("Landed mid-build")]
        )))
        let (_, built) = plan.build()
        document.finishSnapshot(plan, built: built)

        let next = document.beginSnapshot()
        #expect(next.reused["B1"] == nil)
        #expect(Set(next.reused.keys) == Set(document.rootIDs(onPage: document.firstPageID)).subtracting(["B1"]))
        #expect(next.build().document == document.materialize())
    }
}
