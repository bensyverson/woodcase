//
//  PenLayoutIndexIncrementalTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A ``PenLayoutState`` keeps its ``PenLayoutIndex`` up to date by indexing again only
/// the top-level nodes an edit reaches (leaf `ZbYmcX`), and the index it keeps equals one
/// built from scratch after every kind of edit: inserts, deletes, moves between boards
/// and to the top level, new and deleted boards, an edit inside a component that a
/// top-level instance draws, a collaborator's batch and an undo.
@MainActor
struct PenLayoutIndexIncrementalTests {
    /// A host pipeline, as Penumbra runs one: the document, and a layout state it updates
    /// from the document's invalidation after each edit.
    @MainActor
    private final class Host {
        let document: EditableDocument
        var state: PenLayoutState
        let measurer = RecordingTextMeasurer().measurer

        init(_ document: EditableDocument) {
            self.document = document
            document.primeLayoutCache(with: [:])
            document.clearDirtyNodes()
            state = PenLayoutState(document: Self.expand(document), textMeasurer: measurer)
        }

        /// The document as the canvas lays it out.
        static func expand(_ document: EditableDocument) -> PenDocument {
            PenVariableResolver.resolve(document.expanded(for: .canvas))
        }

        /// Takes the edits since the last update, updates the state, and checks the
        /// index it keeps against one built from scratch.
        @discardableResult
        func update(after label: String, sourceLocation: SourceLocation = #_sourceLocation) -> PenLayoutChange {
            let invalidation = document.layoutInvalidation
            if document.isLayoutFullyInvalidated {
                document.primeLayoutCache(with: [:])
            }
            document.clearDirtyNodes()
            let expanded = Self.expand(document)
            let change = state.update(to: expanded, invalidation: invalidation)
            let full = PenLayoutIndex(expanded)
            #expect(state.index == full, "the kept index differs from a fresh one after \(label)", sourceLocation: sourceLocation)
            return change
        }
    }

    /// How many nodes the top-level node holding `id` has in an index.
    private static func boardSize(holding id: String, in index: PenLayoutIndex) -> Int {
        guard let root = index[id]?.root else { return 0 }
        return index.subtree(of: root).count
    }

    private static func fixture() throws -> PenDocument {
        try PenParser.parse(StructuralLayoutFixture.json)
    }

    @Test("A one-node insert into one board indexes that board alone")
    func insertIndexesItsBoard() throws {
        let host = try Host(EditableDocument(from: Self.fixture()))
        try host.document.apply(.insertNode(EditOperation.InsertNode(
            node: StructuralLayoutFixture.text("b1Row4", "B1 row four"), parentID: "b1List", index: 1, pageID: nil
        )))
        let change = host.update(after: "an insert")
        #expect(change.stats.nodesIndexed == Self.boardSize(holding: "b1Row4", in: host.state.index))
        #expect(change.stats.nodesIndexed < host.state.index.count)
    }

    @Test("A property edit indexes nothing")
    func propertyEditIndexesNothing() throws {
        let host = try Host(EditableDocument(from: Self.fixture()))
        try host.document.apply(.setProperties(EditOperation.SetProperties(
            nodeID: "b1Row2", properties: ["kind.content": .string("A longer second row")]
        )))
        let change = host.update(after: "a property edit")
        #expect(change.stats.nodesIndexed == 0)
    }

    @Test("Every local structural edit, and its undo, keeps an index equal to a fresh one")
    func localEditsKeepTheIndex() throws {
        let host = try Host(EditableDocument(from: Self.fixture()))
        let total = host.state.index.count
        let edits: [(String, EditOperation)] = [
            ("a delete", .deleteNode(EditOperation.DeleteNode(nodeID: "b1Row1"))),
            ("a move between boards", .moveNode(EditOperation.MoveNode(nodeID: "b1Row2", newParentID: "b4List", index: 0, pageID: nil))),
            ("a reorder", .moveNode(EditOperation.MoveNode(nodeID: "b4Ghost", newParentID: "B4", index: 0, pageID: nil))),
            ("a move to the top level", .moveNode(EditOperation.MoveNode(nodeID: "b1Row3", newParentID: nil, index: 2, pageID: nil))),
            ("a move back into a board", .moveNode(EditOperation.MoveNode(nodeID: "b1Row3", newParentID: "B2", index: 1, pageID: nil))),
            ("a new board", .insertNode(EditOperation.InsertNode(
                node: PenNode(
                    id: "B6", common: PenNodeCommon(x: .literal(3000), y: .literal(0)),
                    kind: .frame(PenNode.FrameData(layout: .vertical, children: [StructuralLayoutFixture.text("b6Title", "B6")]))
                ),
                parentID: nil, index: 3, pageID: nil
            ))),
            ("a deleted board", .deleteNode(EditOperation.DeleteNode(nodeID: "B4"))),
            ("an insert into a component a top-level instance draws", .insertNode(EditOperation.InsertNode(
                node: StructuralLayoutFixture.text("cardFooter", "Card footer"), parentID: "Card", pageID: nil
            ))),
            ("a delete inside a nested component", .deleteNode(EditOperation.DeleteNode(nodeID: "panelTitle"))),
        ]
        for (label, edit) in edits {
            let inverse = try host.document.prepareInverse(of: edit)
            try host.document.apply(edit)
            let change = host.update(after: label)
            // An edit to `Card` reaches five of the seven boards — more than half — and
            // indexing afresh is the cheaper way there.
            if !label.contains("a top-level instance draws") {
                #expect(change.stats.nodesIndexed < total, "\(label) indexed every node")
            }
            for undo in inverse {
                try host.document.apply(undo)
            }
            host.update(after: "the undo of \(label)")
            try host.document.apply(edit)
            host.update(after: "the redo of \(label)")
        }
    }

    @Test("A collaborator's batch of structural edits keeps an index equal to a fresh one")
    func remoteBatchKeepsTheIndex() throws {
        let source = try Self.fixture()
        let document = EditableDocument(from: source, peerID: PeerID(rawValue: "peer-ana"))
        let peer = SessionTestPeer(Author(name: "claude", peerID: PeerID(rawValue: "peer-claude")), document: source)
        let host = Host(document)
        let total = host.state.index.count
        var batch: [CRDTOperation] = []
        try batch += peer.edit(.insertNode(EditOperation.InsertNode(
            node: StructuralLayoutFixture.text("b1Row4", "B1 row four"), parentID: "b1List", index: 0, pageID: nil
        )))
        try batch += peer.edit(.moveNode(EditOperation.MoveNode(nodeID: "b1Row2", newParentID: "b4List", index: 1, pageID: nil)))
        try batch += peer.edit(.deleteNode(EditOperation.DeleteNode(nodeID: "b4Row1")))
        document.applyRemote(batch)
        let change = host.update(after: "a remote batch")
        #expect(change.stats.nodesIndexed < total)

        try document.applyRemote(peer.edit(.insertNode(EditOperation.InsertNode(
            node: StructuralLayoutFixture.text("cardFooter", "Card footer"), parentID: "Card", pageID: nil
        ))))
        host.update(after: "a remote insert into a component")
        try document.applyRemote(peer.edit(.moveNode(EditOperation.MoveNode(nodeID: "b1Title", newParentID: nil, pageID: nil))))
        host.update(after: "a remote move to the top level")
    }

    @Test("Ids written twice are indexed as a fresh index has them")
    func duplicateIDsMatchAFreshIndex() throws {
        // `Inst1/Card1` is authored beside the expansion of `Inst1`, which clones the
        // component's `Card1` under the same id.
        let document = try EditableDocument(from: PenParser.parse("""
        {
          "version": "2.17",
          "children": [
            { "id": "Card1", "type": "frame", "reusable": true, "x": 900, "y": 0, "layout": "vertical",
              "children": [ { "id": "c1Text", "type": "text", "content": "Card" } ] },
            { "id": "A", "type": "frame", "x": 0, "y": 0, "layout": "vertical",
              "children": [
                { "id": "Inst1", "type": "ref", "ref": "Card1" },
                { "id": "Inst1/Card1", "type": "text", "content": "Authored" }
              ] },
            { "id": "B", "type": "frame", "x": 400, "y": 0, "layout": "vertical",
              "children": [ { "id": "bText", "type": "text", "content": "B" } ] }
          ]
        }
        """))
        let host = Host(document)
        try document.apply(.insertNode(EditOperation.InsertNode(node: StructuralLayoutFixture.text("aText", "A"), parentID: "A", pageID: nil)))
        host.update(after: "an insert beside a duplicate")
        try document.apply(.insertNode(EditOperation.InsertNode(node: StructuralLayoutFixture.text("bMore", "B"), parentID: "B", pageID: nil)))
        host.update(after: "an insert on another board")
    }
}
