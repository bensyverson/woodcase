//
//  PageMergeTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// The three-way rules for pages: existence, header, order, boards matched across pages,
/// and the last page.
@MainActor
struct PageMergeTests {
    private typealias F = PageMergeFixture

    private static func two() throws -> EditableDocument {
        try F.document(F.page("pgOne", [F.rect("rect1")]), F.page("pgTwo", [F.frame("frm01", [F.rect("deep1")])]))
    }

    private static func rename(_ nodeID: String, _ name: String, in document: EditableDocument) throws {
        try document.apply(.setProperties(EditOperation.SetProperties(nodeID: nodeID, properties: ["common.name": .string(name)])))
    }

    private static func renamePage(_ id: String, _ name: String, in document: EditableDocument) throws {
        try document.apply(.updatePage(EditOperation.UpdatePage(pageID: id, name: name, extras: PenExtras())))
    }

    private static func deletePage(_ id: String, in document: EditableDocument) throws {
        try document.apply(.deletePage(EditOperation.DeletePage(pageID: id)))
    }

    private static func move(_ nodeID: String, toPage page: String, in document: EditableDocument) throws {
        try document.apply(.moveNode(EditOperation.MoveNode(nodeID: nodeID, pageID: page)))
    }

    private static func insert(_ id: String, onPage page: String, in document: EditableDocument) throws {
        let node = PenNode(id: id, common: PenNodeCommon(), kind: .rectangle(.init()))
        try document.apply(.insertNode(EditOperation.InsertNode(node: node, pageID: page)))
    }

    private static func subjects(_ result: MergeResult) -> [MergeConflict.Subject] {
        result.conflicts.map(\.subject)
    }

    private static func conflict(_ result: MergeResult, _ subject: MergeConflict.Subject) -> MergeConflict? {
        result.conflicts.first { $0.subject == subject }
    }

    // MARK: - Add, delete

    @Test("A page theirs added arrives with its boards, in its place")
    func theirsAdds() throws {
        let base = try Self.two()
        let theirs = try F.document(
            F.page("pgOne", [F.rect("rect1")]), F.page("pgNew", [F.rect("new01")]),
            F.page("pgTwo", [F.frame("frm01", [F.rect("deep1")])])
        )
        let (merged, result) = try F.merge(base, Self.two(), theirs)
        #expect(merged.materialize() == theirs.materialize())
        #expect(result.conflicts.isEmpty)
        #expect(!result.keepsLocalChanges)
    }

    @Test("A page theirs deleted goes, with its boards")
    func theirsDeletes() throws {
        let theirs = try F.document(F.page("pgOne", [F.rect("rect1")]))
        let (merged, result) = try F.merge(Self.two(), Self.two(), theirs)
        #expect(merged.materialize() == theirs.materialize())
        #expect(result.conflicts.isEmpty)
    }

    @Test("Pages added on both sides are both kept")
    func bothAdd() throws {
        let ours = try Self.two()
        try ours.apply(.insertPage(EditOperation.InsertPage(page: PenPage(id: "pgOur", name: "Ours"))))
        let theirs = try Self.two()
        try theirs.apply(.insertPage(EditOperation.InsertPage(page: PenPage(id: "pgThr", name: "Theirs"))))
        let (merged, result) = try F.merge(Self.two(), ours, theirs)
        #expect(merged.pages.map(\.id) == ["pgOne", "pgTwo", "pgOur", "pgThr"])
        #expect(result.conflicts.isEmpty)
        #expect(result.keepsLocalChanges)
    }

    @Test("A page theirs deleted that ours edited a board of stays, with what must stay on it")
    func deletedExternallyEditedLocally() throws {
        let ours = try Self.two()
        try Self.rename("deep1", "Mine", in: ours)
        let theirs = try Self.two()
        try Self.deletePage("pgTwo", in: theirs)
        let (merged, result) = try F.merge(Self.two(), ours, theirs)
        #expect(F.layout(merged) == ["pgOne: rect1", "pgTwo: frm01"])
        #expect(Self.conflict(result, .pageExistence(pageID: "pgTwo"))?.kind == .editedLocallyDeletedExternally)
        #expect(merged.nodes["deep1"]?.common.name == "Mine")
    }

    @Test("A page theirs deleted that ours renamed or added to stays", arguments: [false, true])
    func deletedExternallyTouchedLocally(adding: Bool) throws {
        let ours = try Self.two()
        if adding {
            try Self.insert("mine1", onPage: "pgTwo", in: ours)
        } else {
            try Self.renamePage("pgTwo", "Mine", in: ours)
        }
        let theirs = try Self.two()
        try Self.deletePage("pgTwo", in: theirs)
        let (merged, result) = try F.merge(Self.two(), ours, theirs)
        #expect(F.layout(merged) == ["pgOne: rect1", adding ? "pgTwo: mine1" : "pgTwo: "])
        #expect(Self.conflict(result, .pageExistence(pageID: "pgTwo"))?.kind == .editedLocallyDeletedExternally)
    }

    @Test("A page theirs deleted keeps a component ours instances elsewhere")
    func keptForInstance() throws {
        func document() throws -> EditableDocument {
            try F.document(F.page("pgOne", [F.rect("rect1")]), F.page("pgTwo", [F.component("comp1"), F.rect("rect2")]))
        }
        let ours = try document()
        try ours.apply(.insertNode(EditOperation.InsertNode(
            node: PenNode(id: "mine1", common: PenNodeCommon(), kind: .ref(PenNode.RefData(ref: "comp1"))), pageID: "pgOne"
        )))
        let theirs = try document()
        try Self.deletePage("pgTwo", in: theirs)
        let (merged, result) = try F.merge(document(), ours, theirs)
        #expect(F.layout(merged) == ["pgOne: rect1 mine1", "pgTwo: comp1"])
        #expect(Self.conflict(result, .pageExistence(pageID: "pgTwo"))?.kind == .componentKeptForLocalInstance)
    }

    @Test("A page theirs deleted after moving its boards away goes")
    func movedThenDeleted() throws {
        let theirs = try Self.two()
        try Self.move("frm01", toPage: "pgOne", in: theirs)
        try Self.deletePage("pgTwo", in: theirs)
        let ours = try Self.two()
        try Self.rename("frm01", "Mine", in: ours)
        let (merged, result) = try F.merge(Self.two(), ours, theirs)
        #expect(F.layout(merged) == ["pgOne: rect1 frm01"])
        #expect(result.conflicts.isEmpty)
        #expect(merged.nodes["frm01"]?.common.name == "Mine")
    }

    @Test("A page ours deleted stays deleted, and the conflict carries theirs' page")
    func deletedLocallyEditedExternally() throws {
        let ours = try Self.two()
        try Self.deletePage("pgTwo", in: ours)
        let theirs = try Self.two()
        try Self.rename("deep1", "Theirs", in: theirs)
        try Self.insert("new01", onPage: "pgTwo", in: theirs)
        let (merged, result) = try F.merge(Self.two(), ours, theirs)
        #expect(F.layout(merged) == ["pgOne: rect1"])
        let conflict = try #require(Self.conflict(result, .pageExistence(pageID: "pgTwo")))
        #expect(conflict.kind == .deletedLocallyEditedExternally)
        guard case let .dictionary(page)? = conflict.theirs, case let .array(children)? = page["children"] else {
            Issue.record("no subtree: \(String(describing: conflict.theirs))")
            return
        }
        #expect(children.count == 2)
        #expect(Self.conflict(result, .existence(nodeID: "new01"))?.kind == .orphanedExternalInsert)
    }

    @Test("A board theirs moved onto a page ours deleted keeps ours' place, never deleted")
    func movedOntoDeletedPage() throws {
        let ours = try Self.two()
        try Self.deletePage("pgTwo", in: ours)
        let theirs = try Self.two()
        try Self.move("rect1", toPage: "pgTwo", in: theirs)
        let (merged, result) = try F.merge(Self.two(), ours, theirs)
        #expect(F.layout(merged) == ["pgOne: rect1"])
        let conflict = try #require(Self.conflict(result, .parent(nodeID: "rect1")))
        #expect(conflict.ours == .string("pgOne"))
        #expect(conflict.theirs == .string("pgTwo"))
    }

    // MARK: - The last page

    @Test("When the two sides delete every page between them, theirs' deletion is not taken")
    func lastPage() throws {
        let ours = try Self.two()
        try Self.deletePage("pgOne", in: ours)
        let theirs = try Self.two()
        try Self.deletePage("pgTwo", in: theirs)
        let (merged, result) = try F.merge(Self.two(), ours, theirs)
        #expect(F.layout(merged) == ["pgTwo: "])
        #expect(Self.conflict(result, .pageExistence(pageID: "pgTwo"))?.kind == .lastPageKept)
        #expect(result.keepsLocalChanges)
    }

    // MARK: - Header

    @Test("A page theirs renamed takes the name; one both renamed keeps ours and says so", arguments: [false, true])
    func renames(both: Bool) throws {
        let ours = try Self.two()
        if both {
            try Self.renamePage("pgTwo", "Ours", in: ours)
        }
        let theirs = try Self.two()
        try Self.renamePage("pgTwo", "Theirs", in: theirs)
        let (merged, result) = try F.merge(Self.two(), ours, theirs)
        #expect(merged.page(id: "pgTwo")?.name == (both ? "Ours" : "Theirs"))
        #expect(Self.subjects(result) == (both ? [.pageName(pageID: "pgTwo")] : []))
    }

    @Test("A page's name and each extra merge apart")
    func headerPerField() throws {
        func document(name: String, extras: String) throws -> EditableDocument {
            try F.document(F.page("pgOne"), F.page("pgTwo", name: name, extras: extras))
        }
        let base = try document(name: "Parts", extras: #""aa":1,"bb":1"#)
        let ours = try document(name: "Ours", extras: #""aa":2,"bb":1"#)
        let theirs = try document(name: "Parts", extras: #""aa":3,"bb":4,"cc":5"#)
        let (merged, result) = F.merge(base, ours, theirs)
        let page = try #require(merged.page(id: "pgTwo"))
        #expect(page.name == "Ours")
        #expect(page.extras["aa"] == .int(2))
        #expect(page.extras["bb"] == .int(4))
        #expect(page.extras["cc"] == .int(5))
        #expect(Self.subjects(result) == [.pageExtra(pageID: "pgTwo", key: "aa")])
    }

    // MARK: - Order

    private static func three(_ order: [String]) throws -> EditableDocument {
        try EditableDocument(from: PenParser.parse(
            #"{"version":"2.26","children":[\#(order.map { F.page($0) }.joined(separator: ","))]}"#
        ))
    }

    @Test("A reorder theirs made is taken; two different ones keep ours' and say so", arguments: [false, true])
    func reorders(both: Bool) throws {
        let ours = try Self.three(both ? ["pgBbb", "pgAaa", "pgCcc"] : ["pgAaa", "pgBbb", "pgCcc"])
        let theirs = try Self.three(["pgCcc", "pgAaa", "pgBbb"])
        let (merged, result) = try F.merge(Self.three(["pgAaa", "pgBbb", "pgCcc"]), ours, theirs)
        #expect(merged.pages.map(\.id) == (both ? ["pgBbb", "pgAaa", "pgCcc"] : ["pgCcc", "pgAaa", "pgBbb"]))
        #expect(Self.subjects(result) == (both ? [.pageOrder] : []))
    }

    @Test("Boards both sides reordered on a later page keep ours' order, reported by page id")
    func boardOrderOnLaterPage() throws {
        func document(_ boards: [String]) throws -> EditableDocument {
            try F.document(F.page("pgOne"), F.page("pgTwo", boards.map { F.rect($0) }))
        }
        let (merged, result) = try F.merge(
            document(["aaaa1", "bbbb1", "cccc1"]), document(["bbbb1", "aaaa1", "cccc1"]),
            document(["cccc1", "aaaa1", "bbbb1"])
        )
        #expect(F.layout(merged) == ["pgOne: ", "pgTwo: bbbb1 aaaa1 cccc1"])
        #expect(Self.subjects(result) == [.childOrder(parentID: "pgTwo")])
    }

    // MARK: - Boards across pages

    @Test("A board theirs moved to another page is one board, with ours' pending edit")
    func movedBoardWithPendingEdit() throws {
        let ours = try Self.two()
        try Self.rename("frm01", "Mine", in: ours)
        let theirs = try Self.two()
        try Self.move("frm01", toPage: "pgOne", in: theirs)
        let (merged, result) = try F.merge(Self.two(), ours, theirs)
        #expect(F.layout(merged) == ["pgOne: rect1 frm01", "pgTwo: "])
        #expect(merged.nodes["frm01"]?.common.name == "Mine")
        #expect(result.conflicts.isEmpty)
    }

    @Test("A board each side moved to a different page keeps ours', reported with the page ids")
    func movedBothWays() throws {
        let base = try Self.three(["pgAaa", "pgBbb", "pgCcc"])
        try Self.insert("brd01", onPage: "pgAaa", in: base)
        let ours = EditableDocument(from: base.materialize())
        try Self.move("brd01", toPage: "pgBbb", in: ours)
        let theirs = EditableDocument(from: base.materialize())
        try Self.move("brd01", toPage: "pgCcc", in: theirs)
        let (merged, result) = F.merge(base, ours, theirs)
        #expect(merged.pageID(containing: "brd01") == "pgBbb")
        let conflict = try #require(Self.conflict(result, .parent(nodeID: "brd01")))
        #expect(conflict.base == .string("pgAaa"))
        #expect(conflict.ours == .string("pgBbb"))
        #expect(conflict.theirs == .string("pgCcc"))
    }

    @Test("A board theirs deleted that ours moved to another page is kept there")
    func movedLocallyDeletedExternally() throws {
        let ours = try Self.two()
        try Self.move("rect1", toPage: "pgTwo", in: ours)
        let theirs = try Self.two()
        try theirs.apply(.deleteNode(EditOperation.DeleteNode(nodeID: "rect1")))
        let (merged, result) = try F.merge(Self.two(), ours, theirs)
        #expect(F.layout(merged) == ["pgOne: ", "pgTwo: frm01 rect1"])
        #expect(Self.conflict(result, .existence(nodeID: "rect1"))?.kind == .editedLocallyDeletedExternally)
    }

    // MARK: - One id, two kinds

    @Test("A page theirs added under an id ours added as a node is dropped, and says so")
    func oursNodeTheirsPage() throws {
        let ours = try Self.two()
        try Self.insert("twin1", onPage: "pgOne", in: ours)
        let theirs = try Self.two()
        try theirs.apply(.insertPage(EditOperation.InsertPage(page: PenPage(
            id: "twin1", name: "Twin", children: [PenNode(id: "kid01", common: PenNodeCommon(), kind: .rectangle(.init()))]
        ))))
        let (merged, result) = try F.merge(Self.two(), ours, theirs)
        #expect(F.layout(merged) == ["pgOne: rect1 twin1", "pgTwo: frm01"])
        #expect(Self.conflict(result, .pageExistence(pageID: "twin1"))?.kind == .addedTwice)
        #expect(Self.conflict(result, .existence(nodeID: "kid01"))?.kind == .orphanedExternalInsert)
    }

    @Test("A node theirs added under an id ours added as a page is dropped, and says so")
    func oursPageTheirsNode() throws {
        let ours = try Self.two()
        try ours.apply(.insertPage(EditOperation.InsertPage(page: PenPage(id: "twin1", name: "Twin"))))
        let theirs = try Self.two()
        try Self.insert("twin1", onPage: "pgOne", in: theirs)
        let (merged, result) = try F.merge(Self.two(), ours, theirs)
        #expect(F.layout(merged) == ["pgOne: rect1", "pgTwo: frm01", "twin1: "])
        #expect(Self.conflict(result, .existence(nodeID: "twin1"))?.kind == .addedTwice)
    }

    @Test("A node ours kept for an edit wins over the page theirs put in its place")
    func keptNodeOverPage() throws {
        let ours = try Self.two()
        try Self.rename("rect1", "Mine", in: ours)
        let theirs = try Self.two()
        try theirs.apply(.deleteNode(EditOperation.DeleteNode(nodeID: "rect1")))
        try theirs.apply(.insertPage(EditOperation.InsertPage(page: PenPage(id: "rect1", name: "Was a node"))))
        let (merged, result) = try F.merge(Self.two(), ours, theirs)
        #expect(F.layout(merged) == ["pgOne: rect1", "pgTwo: frm01"])
        #expect(Self.conflict(result, .pageExistence(pageID: "rect1"))?.kind == .addedTwice)
    }

    // MARK: - Components ours deleted

    @Test("A component ours deleted that theirs now instances is reported", arguments: [false, true])
    func instancedExternally(onNewPage: Bool) throws {
        func document() throws -> EditableDocument {
            try F.document(F.page("pgOne", [F.component("comp1"), F.rect("rect1")]))
        }
        let ours = try document()
        try ours.apply(.deleteNode(EditOperation.DeleteNode(nodeID: "comp1")))
        let theirs = try document()
        let ref = PenNode(id: "inst1", common: PenNodeCommon(), kind: .ref(PenNode.RefData(ref: "comp1")))
        if onNewPage {
            try theirs.apply(.insertPage(EditOperation.InsertPage(page: PenPage(id: "pgNew", name: "N", children: [ref]))))
        } else {
            try theirs.apply(.insertNode(EditOperation.InsertNode(node: ref, pageID: "pgOne")))
        }
        let (_, result) = try F.merge(document(), ours, theirs)
        #expect(Self.conflict(result, .existence(nodeID: "comp1"))?.kind == .deletedLocallyEditedExternally)
    }

    // MARK: - Idempotence

    @Test("Merging the same external version again emits nothing")
    func twice() throws {
        let ours = try Self.two()
        try Self.deletePage("pgOne", in: ours)
        let theirs = try Self.two()
        try Self.deletePage("pgTwo", in: theirs)
        try theirs.apply(.insertNode(EditOperation.InsertNode(
            node: PenNode(id: "new01", common: PenNodeCommon(), kind: .rectangle(.init())), pageID: "pgOne"
        )))
        let base = try Self.two()
        let (merged, _) = F.merge(base, ours, theirs)
        #expect(DocumentMerge.merge(base: base, ours: merged, theirs: theirs).operations.isEmpty)
    }
}
