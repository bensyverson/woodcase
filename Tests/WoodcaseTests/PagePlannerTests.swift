//
//  PagePlannerTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// The planner's page verbs: add, rename, reorder, and moving a board to a page.
@MainActor
struct PagePlannerTests {
    private let document: EditableDocument

    init() throws {
        document = try PageVerbFixture.document()
    }

    private func apply(_ operations: [EditOperation]) throws {
        try PageVerbFixture.apply(operations, to: document)
    }

    private func names() -> [String?] {
        document.pages.map(\.name)
    }

    @Test("A new page gets a random id and goes last, or where asked")
    func add() throws {
        let last = try EditPlanner.planAddPage(name: "Extras", in: document)
        try apply(last.operations)
        let first = try EditPlanner.planAddPage(name: "Cover", at: 0, in: document)
        try apply(first.operations)
        #expect(names() == ["Cover", "Home", "Parts", "Extras"])
        #expect(first.pageID != last.pageID)
        #expect(!["page", "page2", "page3"].contains(last.pageID))
        #expect(document.page(id: last.pageID)?.rootIDs.isEmpty == true)
    }

    @Test("A page name may repeat")
    func duplicateName() throws {
        try apply(EditPlanner.planAddPage(name: "Home", in: document).operations)
        try apply(EditPlanner.planRenamePage("pgTwo", name: "Home", in: document))
        #expect(names() == ["Home", "Home", "Home"])
    }

    @Test("A blank page name is refused where a page is authored", arguments: ["", "  ", "\n\t"])
    func blankName(name: String) {
        expectRefusal("blankPageName") { try EditPlanner.planAddPage(name: name, in: document) }
        expectRefusal("blankPageName") { try EditPlanner.planRenamePage("pgOne", name: name, in: document) }
    }

    @Test("A rename keeps the page's other keys")
    func rename() throws {
        let kept = try PageAddressFixture.document(pages: #"""
        {"type":"page","id":"pgOne","name":"Home","color":"red","children":[]},
        {"type":"page","id":"pgTwo","name":"Parts","children":[]}
        """#)
        try PageVerbFixture.apply(EditPlanner.planRenamePage("pgOne", name: "Start", in: kept), to: kept)
        #expect(kept.page(id: "pgOne")?.name == "Start")
        #expect(kept.page(id: "pgOne")?.extras.keys.contains("color") == true)
    }

    @Test("A page moves to the position asked for")
    func reorder() throws {
        try apply(EditPlanner.planMovePage("pgTwo", to: 0, in: document))
        #expect(names() == ["Parts", "Home"])
    }

    @Test("A position past the pages is refused, and so is a page the document lacks")
    func reorderRefusals() {
        expectRefusal("invalidIndex") { try EditPlanner.planMovePage("pgTwo", to: 2, in: document) }
        expectRefusal("pageNotFound") { try EditPlanner.planMovePage("nope1", to: 0, in: document) }
        expectRefusal("pageNotFound") { try EditPlanner.planRenamePage("nope1", name: "A", in: document) }
    }

    private func move(_ ids: [String], toPage page: String, at index: Int? = nil) throws -> PageMovePlan {
        let plan = try EditPlanner.planMove(
            nodeIDs: ids, toPage: page, at: index, in: document, layout: PageVerbFixture.layout(document)
        )
        try apply(plan.operations)
        return plan
    }

    private func overlaps() -> [RootOverlap] {
        RootOverlap.overlaps(in: document)
    }

    @Test("A board moves to a page, past any board it would cover")
    func moveBoard() throws {
        let plan = try move(["cmp01"], toPage: "pgOne", at: 0)
        #expect(document.rootIDs(onPage: "pgOne").first == "cmp01")
        #expect(!document.rootIDs(onPage: "pgTwo").contains("cmp01"))
        #expect(plan.placed.map(\.id) == ["cmp01"])
        #expect(overlaps().isEmpty)
    }

    @Test("Nodes lifted from inside boards onto an empty page are placed apart")
    func moveNestedToEmptyPage() throws {
        let page = try EditPlanner.planAddPage(name: "Empty", in: document)
        try apply(page.operations)
        _ = try move(["chp01", "loc01"], toPage: page.pageID)
        #expect(document.rootIDs(onPage: page.pageID) == ["chp01", "loc01"])
        #expect(overlaps().isEmpty)
    }

    @Test("Nodes lifted onto a page with boards are placed past them, and apart")
    func moveNestedPastBoards() throws {
        _ = try move(["chp01", "loc01"], toPage: "pgOne")
        #expect(overlaps().isEmpty)
    }

    @Test("A board holding a locked node moves to another page; a locked board does not")
    func locks() throws {
        try document.apply(.setProperties(EditOperation.SetProperties(
            nodeID: "chp01", properties: [PenMetadata.WoodcaseKey.locked.propertyPath: true]
        )))
        _ = try move(["lib01"], toPage: "pgOne")
        #expect(document.pageID(containing: "chp01") == "pgOne")
        expectRefusal("nodeLocked") { try move(["chp01"], toPage: "pgTwo") }
    }

    @Test("A move to a page the document lacks, or past its boards, is refused")
    func moveRefusals() {
        expectRefusal("pageNotFound") { try move(["cmp01"], toPage: "nope1") }
        expectRefusal("invalidIndex") { try move(["cmp01"], toPage: "pgOne", at: 9) }
    }
}
