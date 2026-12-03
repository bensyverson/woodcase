//
//  PageSpatialTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Boards on different pages share coordinates, so nothing that compares positions may
/// reach across pages: canvas rects, hit tests, connection routes and overlaps.
@Suite("Pages in spatial queries")
struct PageSpatialTests {
    private static func editable() throws -> EditableDocument {
        try EditableDocument(from: PageSpaceFixture.document())
    }

    // MARK: - Canvas rects

    @Test("Canvas rects are one page's, the first unless another is named")
    func canvasRectsArePerPage() throws {
        let (document, rects) = try PageSpaceFixture.settled()
        let first = PenLayoutEngine.canvasRects(in: document, layoutRects: rects)
        #expect(Set(first.keys) == ["redA1", "grnA2", "cnOne", "cnCrs"])
        let second = PenLayoutEngine.canvasRects(in: document, layoutRects: rects, pageID: "pgTwo")
        #expect(second["dot01"] == PenRect(x: 60, y: 60, width: 20, height: 20))
        #expect(second["redA1"] == nil)
        #expect(PenLayoutEngine.canvasRects(in: document, layoutRects: rects, pageID: "nothing").isEmpty)
    }

    @Test("A node on a later page is found, in its page's coordinates")
    func nodeQueriesReachLaterPages() throws {
        let (document, rects) = try PageSpaceFixture.settled()
        let dot = PenRect(x: 60, y: 60, width: 20, height: 20)
        #expect(PenLayoutEngine.absoluteRects(under: "bluB1", in: document, layoutRects: rects)["dot01"] != nil)
        #expect(PenLayoutEngine.canvasPlacement(of: "dot01", in: document, layoutRects: rects)?.bounds == dot)
        #expect(PenLayoutEngine.canvasPaintedExtent(of: "dot01", in: document, layoutRects: rects) == dot)
        #expect(document.pageID(containing: "dot01") == "pgTwo")
        #expect(document.pageID(containing: "redA1") == "pgOne")
        #expect(document.pageID(containing: "nothing") == nil)
    }

    @Test("A selection spanning pages has no painted extent; one on a later page does")
    func selectionExtent() throws {
        let (document, rects) = try PageSpaceFixture.settled()
        let both = PenLayoutEngine.canvasPaintedExtent(of: ["bluB1", "bluB3"], in: document, layoutRects: rects)
        #expect(both == PenRect(x: 50, y: 50, width: 450, height: 100))
        #expect(PenLayoutEngine.canvasPaintedExtent(of: ["redA1", "bluB3"], in: document, layoutRects: rects) == nil)
    }

    // MARK: - Connections

    @Test("A connection's endpoints are found on its own page only")
    func connectionRoutesStayOnPage() throws {
        let (document, rects) = try PageSpaceFixture.settled()
        let first = PenLayoutEngine.connectionEndpointRects(in: document, layoutRects: rects)
        let second = PenLayoutEngine.connectionEndpointRects(in: document, layoutRects: rects, pageID: "pgTwo")
        let cross = try #require(document.pages[0].children.first { $0.id == "cnCrs" })
        let own = try #require(document.pages[1].children.first { $0.id == "cnTwo" })
        #expect(own.connectionRoute(in: second) != nil)
        #expect(cross.connectionRoute(in: first) == nil)
        #expect(cross.connectionRoute(in: second) == nil)
    }

    @Test("The connection index lists every page's connections, joins none across pages and follows components")
    func connectionIndexStaysOnPage() throws {
        let index = try PenConnectionIndex(PageSpaceFixture.document())
        #expect(index.connectionIDs == ["cnOne", "cnCrs", "cnTwo"])
        #expect(index.connections(affectedBy: ["bluB3"]) == ["cnTwo"])
        #expect(index.connections(attachedTo: "bluB3") == ["cnTwo"])
        #expect(index.connections(affectedBy: ["redA1"]) == ["cnOne", "cnCrs"])

        // A component may live on another page than its instance: a change to it still
        // moves the instance's connector.
        let crossComponent = try PenParser.parse(Data(#"""
        {"version":"2.26","children":[
        {"type":"page","id":"pgOne","name":"Home","children":[
         {"type":"ref","id":"inst1","ref":"comp1"},
         {"type":"rectangle","id":"rect1","x":200,"width":5,"height":5},
         {"type":"connection","id":"cnOne","source":{"path":"inst1/dot01","anchor":"right"},
          "target":{"path":"rect1","anchor":"left"}}]},
        {"type":"page","id":"pgTwo","name":"Parts","children":[
         {"type":"frame","id":"comp1","reusable":true,"width":50,"height":50,"children":[
          {"type":"rectangle","id":"dot01","width":5,"height":5}]}]}]}
        """#.utf8))
        #expect(PenConnectionIndex(crossComponent).connections(affectedBy: ["dot01"]) == ["cnOne"])
    }

    // MARK: - Overlaps

    @Test("Overlaps pair boards of one page only, on every page")
    func overlapsStayOnPage() throws {
        let document = try Self.editable()
        #expect(RootOverlap.overlaps(in: document).map(\.pair) == [RootOverlap.Pair("bluB1", "bluB2")])
    }

    @Test("A page's roots are that page's, the first unless another is named")
    func rootsArePerPage() throws {
        let document = try Self.editable()
        #expect(RootOverlap.roots(in: document).map(\.id) == ["redA1", "grnA2", "cnOne", "cnCrs"])
        #expect(RootOverlap.roots(in: document, pageID: "pgTwo").map(\.id) == ["bluB1", "bluB2", "bluB3", "cnTwo"])
        #expect(document.rootRects()["bluB1"] == PenRect(x: 50, y: 50, width: 100, height: 100))
    }

    @Test("A write that overlaps boards on a later page is noticed; one that only crosses pages is not")
    func introducedOverlaps() throws {
        let document = try Self.editable()
        let before = RootOverlap.baseline(in: document)

        var common = try #require(document.nodes["bluB3"]?.common)
        common.x = .literal(0)
        common.y = .literal(0)
        try document.apply(.updateCommon(EditOperation.UpdateCommon(nodeID: "bluB3", common: common)))

        #expect(RootOverlap.introduced(since: before, in: document).map(\.pair) == [RootOverlap.Pair("bluB1", "bluB3")])
    }

    @Test("A click finds the board on the page asked about")
    func boardAtPoint() throws {
        let document = try Self.editable()
        let point = PenPoint(x: 75, y: 75)
        #expect(document.board(at: point) == "redA1")
        #expect(document.board(at: point, onPage: "pgTwo") == "bluB1")
        #expect(document.board(at: PenPoint(x: 25, y: 25), onPage: "pgTwo") == nil)
    }

    @Test("The artboard overlap lint pairs rows of one page only")
    func lintOverlapStaysOnPage() throws {
        let document = try Self.editable()
        let settled = SettledTree(document: document, theme: [:])
        let rows = ["redA1", "bluB1", "bluB2"].map { id in
            TreeRow(
                id: id, address: id, rev: "", depth: 0, type: "frame", name: nil, rect: settled.rects[id],
                clip: .none, isReusable: false, isInstance: false, isSlot: false, childCount: 0, properties: nil
            )
        }
        let findings = DocumentLinter.artboardOverlaps(rows: rows, in: document)
        #expect(Set(findings.keys) == ["bluB2"])
        #expect(findings["bluB2"]?.count == 1)
    }

    // MARK: - Settled reads

    @Test("A settled tree holds every page, whole and reused")
    func settledTreeCoversEveryPage() throws {
        let document = try Self.editable()
        let sizes = TextSizeCache()
        let whole = SettledTree(document: document, theme: [:])
        let reusing = SettledTree(document: document, theme: [:], textSizes: sizes, reusing: nil)
        for settled in [whole, reusing] {
            #expect(settled.rects["dot01"] == PenRect(x: 10, y: 10, width: 20, height: 20))
            #expect(settled.absoluteRects["dot01"] == PenRect(x: 60, y: 60, width: 20, height: 20))
            #expect(settled.nodes["dot01"] != nil)
        }
    }
}
