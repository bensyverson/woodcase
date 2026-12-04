//
//  FlatStoreJournalTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// The journal keeps each entry as it was before the change first wrote it, and knows
/// when a change placed nothing.
@MainActor
struct FlatStoreJournalTests {
    /// A frame holding two rectangles.
    private let document = PenDocument(children: [
        PenNode(id: "F", common: PenNodeCommon(name: "F"), kind: .frame(PenNode.FrameData(children: ["a", "b"].map {
            PenNode(id: $0, common: PenNodeCommon(name: $0), kind: .rectangle(PenNode.RectangleData()))
        }))),
    ])

    @Test("the first note of an entry wins")
    func firstNoteWins() {
        let editable = EditableDocument(from: document)
        var journal = FlatStoreJournal()
        journal.noteNode("a", in: editable)
        journal.noteChildren(of: "F", in: editable)
        editable.children["F"] = ["b"]
        editable.nodes["a"]?.common.name = "renamed"
        journal.noteNode("a", in: editable)
        journal.noteChildren(of: "F", in: editable)

        #expect(journal.nodes["a"]??.common.name == "a")
        #expect(journal.children["F"] == .some(["a", "b"]))
    }

    @Test("a node the change creates is noted as absent, and the pages under nil")
    func absenceAndRoot() {
        let editable = EditableDocument(from: document)
        var journal = FlatStoreJournal()
        journal.noteNode("new", in: editable)
        journal.noteChildren(of: nil, in: editable)

        #expect(journal.nodes.keys.contains("new"))
        #expect(journal.nodes["new"] == .some(nil))
        #expect(journal.pages?.first?.rootIDs == ["F"])
    }

    @Test("a change that wrote only content moves nothing; one that created a node does")
    func movesNothing() {
        let editable = EditableDocument(from: document)
        var content = FlatStoreJournal()
        content.noteNode("a", in: editable)
        #expect(content.movesNothing(in: editable))

        var creation = FlatStoreJournal()
        creation.noteNode("c", in: editable)
        editable.nodes["c"] = PenNode(id: "c", common: PenNodeCommon(), kind: .rectangle(PenNode.RectangleData()))
        #expect(!creation.movesNothing(in: editable))
    }

    @Test("a local move notes the node's parent and both lists")
    func moveFootprint() {
        let editable = EditableDocument(from: document)
        var journal = FlatStoreJournal()
        journal.noteFootprint(of: .moveNode(EditOperation.MoveNode(nodeID: "a", newParentID: nil, pageID: nil)), in: editable)

        #expect(journal.parents["a"] == .some("F"))
        #expect(journal.children.keys.contains("F"))
        #expect(journal.pages?.first?.rootIDs == ["F"])
    }

    @Test("a local retype notes the node and both its lists")
    func retypeFootprint() {
        let editable = EditableDocument(from: document)
        var journal = FlatStoreJournal()
        journal.noteFootprint(of: .updateKind(EditOperation.UpdateKind(nodeID: "a", kind: .group(PenNode.GroupData()))), in: editable)

        #expect(journal.nodes.keys.contains("a"))
        #expect(journal.parents["a"] == .some("F"))
        #expect(journal.children.keys.contains("F"))
        #expect(journal.children.keys.contains("a"))
    }
}
