//
//  PenClipPastePagesTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A paste into a document of several pages goes to the page it is asked for, "in place"
/// meaning the same coordinates on that page, and a board already there at those
/// coordinates does not push it away.
struct PenClipPastePagesTests {
    private static let source = """
    {"version":"2.26","children":[
     {"id":"Card","type":"frame","name":"Card","x":100,"y":50,"width":60,"height":40,"layout":"none"}]}
    """

    private static let target = """
    {"version":"2.26","children":[
     {"type":"page","id":"pgOne","name":"Home","children":[
      {"id":"Anchor","type":"frame","name":"Anchor","x":100,"y":50,"width":60,"height":40,"layout":"none"}]},
     {"type":"page","id":"pgTwo","name":"Parts","children":[
      {"id":"Other","type":"frame","name":"Other","x":100,"y":50,"width":60,"height":40,"layout":"none"},
      {"id":"Chip","type":"frame","name":"Chip","x":400,"y":0,"width":20,"height":20,"layout":"none"}]}]}
    """

    private func clip() throws -> PenClip {
        try PenClip.extract(nodeIDs: ["Card"], from: PasteFixture.document(Self.source))
    }

    @Test("Paste in place onto the second page lands there, at the same coordinates")
    func inPlaceOnPage() throws {
        let document = try PasteFixture.document(Self.target)
        let plan = try clip().plan(into: document, at: .inPlace, onPage: "pgTwo")

        let insert = try #require(PasteFixture.contentInserts(plan).first)
        #expect(insert.pageID == "pgTwo")
        #expect(insert.parentID == nil)
        #expect(insert.node.common.x == .literal(100))
        #expect(insert.node.common.y == .literal(50))
        try PasteFixture.apply(plan, to: document)
        #expect(document.rootIDs(onPage: "pgTwo").count == 3)
        #expect(document.rootIDs(onPage: "pgOne") == ["Anchor"])
    }

    @Test("Paste in place without a page still goes to the first")
    func inPlaceDefaultPage() throws {
        let document = try PasteFixture.document(Self.target)
        let plan = try clip().plan(into: document, at: .inPlace)

        let insert = try #require(PasteFixture.contentInserts(plan).first)
        #expect(insert.pageID == nil)
        try PasteFixture.apply(plan, to: document)
        #expect(document.rootIDs(onPage: "pgOne").count == 2)
        #expect(document.rootIDs(onPage: "pgTwo").count == 2)
    }

    @Test("Paste at a point on the second page puts the copy's corner there on that page")
    func atPointOnPage() throws {
        let document = try PasteFixture.document(Self.target)
        let plan = try clip().plan(into: document, at: .at(topLeft: PenPoint(x: 700, y: 20), in: nil), onPage: "pgTwo")

        let insert = try #require(PasteFixture.contentInserts(plan).first)
        #expect(insert.pageID == "pgTwo")
        #expect(insert.node.common.x == .literal(700))
        #expect(insert.node.common.y == .literal(20))
    }

    @Test("Paste after a root of the second page goes to that root's page, beside it")
    func afterRoot() throws {
        let document = try PasteFixture.document(Self.target)
        let plan = try clip().plan(into: document, at: .after(siblingID: "Chip"))

        let insert = try #require(PasteFixture.contentInserts(plan).first)
        #expect(insert.pageID == "pgTwo")
        #expect(insert.index == 2)
        #expect(insert.node.common.x == .literal(400 + 20 + RootOverlap.margin))
    }

    @Test("Paste where copied lands on the page asked for")
    func whereCopiedOnPage() throws {
        let document = try PasteFixture.document(Self.target)
        let plan = try clip().plan(into: document, at: .whereCopied(documentID: nil), onPage: "pgTwo")

        let insert = try #require(PasteFixture.contentInserts(plan).first)
        #expect(insert.pageID == "pgTwo")
    }

    @Test("A paste onto a page the document lacks is refused")
    func missingPage() throws {
        let document = try PasteFixture.document(Self.target)
        #expect(throws: EditingError.pageNotFound(id: "nope")) {
            _ = try clip().plan(into: document, at: .inPlace, onPage: "nope")
        }
    }
}
