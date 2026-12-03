//
//  PageLayoutTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Layout, incremental layout and the layout index over a document of several pages:
/// every page is laid out, each in its own coordinates, and the index knows which page
/// each node is on.
@Suite("Pages in layout")
struct PageLayoutTests {
    private static func editable() throws -> EditableDocument {
        try EditableDocument(from: PageSpaceFixture.document())
    }

    private static func fullLayout(_ document: EditableDocument) -> [String: PenRect] {
        PenLayoutEngine.layout(PenVariableResolver.resolve(document.expandedDocument().0))
    }

    @Test("A layout holds every page's nodes, each in its own page's coordinates")
    func layoutCoversEveryPage() throws {
        let (_, rects) = try PageSpaceFixture.settled()
        #expect(rects["redA1"] == PenRect(x: 0, y: 0, width: 100, height: 100))
        #expect(rects["bluB1"] == PenRect(x: 50, y: 50, width: 100, height: 100))
        #expect(rects["dot01"] == PenRect(x: 10, y: 10, width: 20, height: 20))
    }

    @Test("Incremental layout lays a dirty board on a later page out again")
    func incrementalCoversLaterPages() throws {
        let (document, rects) = try PageSpaceFixture.settled()
        var stale = rects
        stale["dot01"] = PenRect(x: 0, y: 0, width: 1, height: 1)
        let again = PenLayoutEngine.layoutIncremental(document, previousRects: stale, dirtyNodeIDs: ["dot01"])
        #expect(again["dot01"] == PenRect(x: 10, y: 10, width: 20, height: 20))
        #expect(again == rects)
    }

    @Test("A subtree on a later page is laid out in place")
    func subtreeOnLaterPage() throws {
        let (document, rects) = try PageSpaceFixture.settled()
        let subtree = PenLayoutEngine.layoutSubtree(rootID: "bluB1", in: document, existingRects: rects)
        #expect(subtree["bluB1"] == PenRect(x: 50, y: 50, width: 100, height: 100))
        #expect(subtree["dot01"] == PenRect(x: 10, y: 10, width: 20, height: 20))
    }

    @Test("The index names each node's page and each page's top-level nodes")
    func indexKnowsPages() throws {
        let (document, _) = try PageSpaceFixture.settled()
        let index = PenLayoutIndex(document)
        #expect(index.pages.map(\.id) == ["pgOne", "pgTwo"])
        #expect(index.roots(onPage: "pgTwo") == ["bluB1", "bluB2", "bluB3", "cnTwo"])
        #expect(index.roots == index.roots(onPage: "pgOne") + index.roots(onPage: "pgTwo"))
        #expect(index.pageID(of: "dot01") == "pgTwo")
        #expect(index.pageID(of: "grnA2") == "pgOne")
        #expect(index.pageID(of: "nothing") == nil)
        #expect(index["bluB1"]?.index == 0)
        #expect(index["grnA2"]?.index == 1)
    }

    @Test("An edit on a later page updates the editing document's layout to the full one")
    func computeLayoutFollowsLaterPageEdit() throws {
        let document = try Self.editable()
        document.computeLayout()
        document.clearDirtyNodes()

        var common = try #require(document.nodes["dot01"]?.common)
        common.x = .literal(33)
        try document.apply(.updateCommon(EditOperation.UpdateCommon(nodeID: "dot01", common: common)))
        let change = document.computeLayout()

        #expect(change.rects["dot01"]?.x == 33)
        #expect(document.layoutRects == Self.fullLayout(document))
    }

    /// The last board of one page moved to be the first of the next leaves the list of
    /// every page's top-level nodes as it was, so the index has to compare page by page.
    @Test("A board moved between pages without changing the overall order changes its page in the index")
    func movedBoardChangesPage() throws {
        let document = try Self.editable()
        document.computeLayout()
        document.clearDirtyNodes()

        try document.apply(.moveNode(EditOperation.MoveNode(nodeID: "cnCrs", index: 0, pageID: "pgTwo")))
        document.computeLayout()

        let state = try #require(document._layoutCache?.state)
        #expect(state.index.pageID(of: "cnCrs") == "pgTwo")
        #expect(state.index == PenLayoutIndex(state.document))
        #expect(document.layoutRects == Self.fullLayout(document))
    }

    static let pageChanges: [EditOperation] = [
        .movePage(EditOperation.MovePage(pageID: "pgTwo", index: 0)),
        .deletePage(EditOperation.DeletePage(pageID: "pgTwo")),
        .insertPage(EditOperation.InsertPage(page: PenPage(id: "pgNew", name: "New", children: [
            PenNode(id: "new01", common: PenNodeCommon(), kind: .rectangle(PenNode.RectangleData(
                width: .fixed(4), height: .fixed(4)
            ))),
        ]), index: 0)),
        .insertPage(EditOperation.InsertPage(page: PenPage(id: "pgNil", name: "Empty"), index: 1)),
    ]

    @Test("After a page operation the layout and index are those of the document as it stands", arguments: pageChanges)
    func layoutFollowsPageOperation(operation: EditOperation) throws {
        let document = try Self.editable()
        document.computeLayout()
        document.clearDirtyNodes()

        try document.apply(operation)
        document.computeLayout()

        let state = try #require(document._layoutCache?.state)
        #expect(document.layoutRects == Self.fullLayout(document))
        #expect(state.index == PenLayoutIndex(state.document))
        #expect(state.index.pages.map(\.id) == document.pages.map(\.id))
    }

    @Test("A preview on a later page equals the layout after committing it")
    func hypotheticalOnLaterPage() throws {
        let (document, rects) = try PageSpaceFixture.settled()
        let state = PenLayoutState(document: document)
        let resized = state.hypothetical([.size("dot01", width: 44, height: 44)])
        #expect(resized.rects["dot01"]?.width == 44)

        let removed = state.hypothetical([.remove("bluB3")])
        #expect(removed.removed == ["bluB3"])
        #expect(state.rects == rects)
    }

    @Test("Painted extents are answered for every page's nodes")
    func paintedExtentsCoverEveryPage() throws {
        let (document, rects) = try PageSpaceFixture.settled()
        let extents = PenLayoutEngine.paintedExtents(in: document, layoutRects: rects)
        #expect(extents["redA1"] == PenRect(x: 0, y: 0, width: 100, height: 100))
        #expect(extents["dot01"] == PenRect(x: 10, y: 10, width: 20, height: 20))
    }

    @Test("Expanding an editing document records the refs of every page")
    func provenanceCoversEveryPage() throws {
        let document = try EditableDocument(from: PageProofFixture.document())
        let (_, context) = document.expandedDocument()
        #expect(context.provenance["inst2"] != nil)
    }
}
