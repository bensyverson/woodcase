//
//  PageStoreReviewProbeTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Probes from the review of the editing store's pages (bb662af).
@MainActor
struct PageStoreReviewProbeTests {
    private static func document(_ json: String = Self.json) throws -> EditableDocument {
        try EditableDocument(from: PenParser.parse(Data(json.utf8)))
    }

    private static let json = #"""
    {"version":"2.26","children":[
    {"type":"page","id":"pgOne","name":"Home","children":[
    {"id":"rect1","type":"rectangle","x":0,"y":0,"width":5,"height":5},
    {"id":"inst1","type":"ref","ref":"comp1","x":100,"y":0},
    {"id":"link1","type":"connection","source":{"path":"inst1","anchor":"right"},"target":{"path":"rect1","anchor":"left"}}]},
    {"type":"page","id":"pgTwo","name":"Parts","children":[
    {"id":"comp1","type":"frame","reusable":true,"x":0,"y":0,"width":50,"height":50,"children":[
    {"id":"dot01","type":"rectangle","width":3,"height":3}]},
    {"id":"inst2","type":"ref","ref":"comp1","x":200,"y":0}]},
    {"type":"page","id":"pgSix","name":"Other","children":[
    {"id":"inst3","type":"ref","ref":"comp1","x":1,"y":1},
    {"id":"frm01","type":"frame","x":30,"y":30,"width":9,"height":9,"children":[]}]}
    ]}
    """#

    private static func board(_ id: String, x: Double = 7) -> PenNode {
        PenNode(id: id, common: PenNodeCommon(x: .literal(x), y: .literal(0)), kind: .rectangle(PenNode.RectangleData(
            width: .fixed(4), height: .fixed(4)
        )))
    }

    /// Operations that change which page is first.
    nonisolated static let firstPageChanges: [EditOperation] = [
        .movePage(EditOperation.MovePage(pageID: "pgSix", index: 0)),
        .movePage(EditOperation.MovePage(pageID: "pgOne", index: 2)),
        .deletePage(EditOperation.DeletePage(pageID: "pgOne")),
        .insertPage(EditOperation.InsertPage(page: PenPage(id: "pgNew", name: "New"), index: 0)),
    ]

    @Test("The layout after the first page changes is the layout of the document as it stands", arguments: firstPageChanges)
    func layoutFollowsFirstPage(operation: EditOperation) throws {
        let document = try Self.document()
        document.computeLayout()
        document.clearDirtyNodes()

        try document.apply(operation)
        document.computeLayout()

        let fresh = EditableDocument(from: document.materialize())
        fresh.computeLayout()
        #expect(document.layoutRects == fresh.layoutRects)
    }

    @Test("A host sees a full layout pass owed after the first page changes", arguments: firstPageChanges)
    func hostSeesFirstPageChange(operation: EditOperation) throws {
        let document = try Self.document()
        document.computeLayout()
        document.clearDirtyNodes()

        try document.apply(operation)

        #expect(document.isLayoutFullyInvalidated)
    }

    @Test("Document order reads later pages page by page")
    func documentOrderAcrossPages() throws {
        let document = try Self.document()
        #expect(document.nodeIDsInDocumentOrder() == [
            "rect1", "inst1", "link1", "comp1", "dot01", "inst2", "inst3", "frm01",
        ])
    }

    @Test("An edit of a page's boards keeps the flattened imports")
    func rootEditsKeepImportCache() throws {
        let document = try Self.document()
        _ = document.importedStore
        try document.apply(.insertNode(EditOperation.InsertNode(node: Self.board("new01"), pageID: nil)))
        #expect(document._importCache != nil)
    }

    @Test(
        "Deleting a page whose id the store would refuse can still be undone",
        .disabled("Issue hkGzAl"),
        arguments: ["a/b", "__root__"]
    )
    func undoDeleteOfOddPageID(id: String) throws {
        let document = try Self.document(#"""
        {"version":"2.26","children":[
        {"type":"page","id":"pgOne","name":"Home"},
        {"type":"page","id":"\#(id)","name":"Odd","children":[{"id":"rect1","type":"rectangle"}]}]}
        """#)
        let before = document.materialize()
        let delete = EditOperation.deletePage(EditOperation.DeletePage(pageID: before.pages[1].id))
        let inverse = try document.prepareInverse(of: delete)
        try document.apply(delete)
        for step in inverse {
            try document.apply(step)
        }
        #expect(document.materialize() == before)
    }

    @Test("Duplicate puts each board's copy after it, on its page")
    func duplicateStaysOnPage() throws {
        let document = try Self.document()
        let plan = try EditPlanner.planDuplicate(nodeIDs: ["frm01", "rect1", "comp1"], in: document)
        for operation in plan.operations {
            try document.apply(operation)
        }
        let copies = plan.placedIDs
        #expect(document.rootIDs(onPage: "pgSix") == ["inst3", "frm01", copies[0]])
        #expect(document.rootIDs(onPage: "pgOne") == ["rect1", copies[1], "inst1", "link1"])
        #expect(document.rootIDs(onPage: "pgTwo") == ["comp1", copies[2], "inst2"])
    }

    @Test("Group never moves a board to another page", .disabled("Issue Dc2JYt"))
    func groupAcrossPages() throws {
        let document = try Self.document()
        let layout = PenLayoutState(document: PenVariableResolver.resolve(document.expandedDocument().0))
        guard let plan = try? EditPlanner.planGroup(
            nodeIDs: ["frm01", "rect1"], kind: .group, in: document, layout: layout
        ) else { return }
        for operation in plan.operations {
            try document.apply(operation)
        }
        #expect(document.pageID(containing: "frm01") == "pgSix")
        #expect(document.pageID(containing: "rect1") == "pgOne")
    }
}
