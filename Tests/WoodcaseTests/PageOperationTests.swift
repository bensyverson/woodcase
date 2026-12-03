//
//  PageOperationTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// The page operations, their undo, and that what an operation does not name keeps its
/// bytes.
@MainActor
struct PageOperationTests {
    private static let json = Data(#"""
    {"version":"2.26","variables":{"brand":{"type":"color","value":"#ff0000"}},"children":[
    {"type":"page","id":"pgOne","name":"Home","children":[
    {"id":"rect1","type":"rectangle","width":5,"height":5},
    {"id":"inst1","type":"ref","ref":"comp1"}]},
    {"type":"page","id":"pgTwo","name":"Parts","metadata":{"type":"x"},"children":[
    {"id":"comp1","type":"frame","reusable":true,"width":50,"height":50,"children":[]},
    {"id":"inst2","type":"ref","ref":"comp1"}]},
    {"type":"page","id":"pgSix","name":"Other","children":[{"id":"frm01","type":"frame","width":9,"height":9}]}
    ]}
    """#.utf8)

    private static func document() throws -> PenDocument {
        try PenParser.parse(json)
    }

    private static func session() throws -> DocumentSession {
        try DocumentSession(document: document(), author: Author(name: "ana", peerID: PeerID(rawValue: "ana")))
    }

    private static func bytes(_ document: EditableDocument) throws -> [String: Data] {
        var result: [String: Data] = [:]
        var whole = document.materialize()
        for page in whole.pages {
            var alone = whole
            alone.pages = [page]
            result[page.id] = try PenParser.encodeCanonical(alone)
        }
        whole.pages = [PenPage()]
        result[""] = try PenParser.encodeCanonical(whole)
        return result
    }

    /// Operations, each with the pages it names.
    nonisolated static let cases: [(EditOperation, Set<String>)] = [
        (.insertPage(EditOperation.InsertPage(
            page: PenPage(id: "pgNew", name: "New", children: [
                PenNode(id: "new01", common: PenNodeCommon(), kind: .rectangle(PenNode.RectangleData())),
            ]),
            index: 1
        )), ["pgNew"]),
        (.deletePage(EditOperation.DeletePage(pageID: "pgSix")), ["pgSix"]),
        (.deletePage(EditOperation.DeletePage(pageID: "pgTwo", instances: .detach)), ["pgOne", "pgTwo"]),
        (.movePage(EditOperation.MovePage(pageID: "pgSix", index: 0)), []),
        (.updatePage(EditOperation.UpdatePage(pageID: "pgTwo", name: "Library", extras: PenExtras())), ["pgTwo"]),
        (.moveNode(EditOperation.MoveNode(nodeID: "comp1", index: 0, pageID: "pgSix")), ["pgTwo", "pgSix"]),
        (.moveNode(EditOperation.MoveNode(nodeID: "inst2", index: 0, pageID: nil)), ["pgTwo"]),
        (.insertNode(EditOperation.InsertNode(
            node: PenNode(id: "new02", common: PenNodeCommon(), kind: .rectangle(PenNode.RectangleData())),
            pageID: "pgSix"
        )), ["pgSix"]),
        (.deleteNode(EditOperation.DeleteNode(nodeID: "inst2")), ["pgTwo"]),
    ]

    @Test("An operation keeps the bytes of every page it does not name, and undo restores all", arguments: cases)
    func untouchedAndUndone(operation: EditOperation, named: Set<String>) throws {
        let session = try Self.session()
        let before = try Self.bytes(session.document)
        let original = session.document.materialize()
        let revision = session.document.documentRevision

        try session.submit(.local(LocalEdit(operations: [operation])))

        let after = try Self.bytes(session.document)
        for (page, data) in before where !named.contains(page) {
            #expect(after[page] == data, "page \(page)")
        }
        #expect(session.document.documentRevision != revision)
        #expect(session.document.documentRevision == EditableDocument(from: session.document.materialize()).documentRevision)

        try session.submit(.undo)
        #expect(session.document.materialize() == original)
        #expect(session.document.documentRevision == revision)

        try session.submit(.redo)
        try session.submit(.undo)
        #expect(session.document.materialize() == original)
    }

    @Test("Recorded forward and inverse operations, replayed, apply and undo", arguments: cases)
    func logRows(operation: EditOperation, named _: Set<String>) throws {
        let document = try EditableDocument(from: Self.document())
        let recorder = ActivityRecorder(
            document: document, file: URL(fileURLWithPath: "/tmp/pages.pen"), identity: "ana", batch: "b1"
        )
        let original = document.materialize()
        let event = try recorder.apply(operation)
        let decoded = try JSONDecoder().decode(ActivityEvent.self, from: JSONEncoder().encode(event))
        let replay = EditableDocument(from: original)
        for step in decoded.forward {
            try replay.apply(step)
        }
        #expect(replay.materialize() == document.materialize())
        for step in decoded.inverse {
            try replay.apply(step)
        }
        #expect(replay.materialize() == original)
    }

    @Test("A board that moves pages is logged with the destination page")
    func moveAcrossPagesRow() throws {
        let document = try EditableDocument(from: Self.document())
        let recorder = ActivityRecorder(
            document: document, file: URL(fileURLWithPath: "/tmp/pages.pen"), identity: "ana", batch: "b1"
        )
        let moved = try recorder.apply(.moveNode(EditOperation.MoveNode(nodeID: "rect1", pageID: "pgSix")))
        #expect(moved.nodes == ["rect1", "pgSix"])
        #expect(moved.paths.last == "Other")
        let added = try recorder.apply(.insertNode(EditOperation.InsertNode(
            node: PenNode(id: "new03", common: PenNodeCommon(), kind: .rectangle(PenNode.RectangleData())),
            pageID: nil
        )))
        #expect(added.nodes == ["new03"])
        guard case let .insertNode(forward)? = added.forward.first else { Issue.record("not an insert"); return }
        #expect(forward.pageID == "pgOne")
    }

    @Test("Page operations refuse what they must, changing nothing")
    func refusals() throws {
        let document = try EditableDocument(from: Self.document())
        let original = document.materialize()
        #expect(throws: EditingError.duplicateNodeID(id: "rect1")) {
            try document.apply(.insertPage(EditOperation.InsertPage(page: PenPage(id: "rect1"))))
        }
        #expect(throws: EditingError.invalidNodeID(id: "__root__")) {
            try document.apply(.insertPage(EditOperation.InsertPage(page: PenPage(id: "__root__"))))
        }
        #expect(throws: EditingError.invalidIndex(index: 3, count: 2)) {
            try document.apply(.movePage(EditOperation.MovePage(pageID: "pgOne", index: 3)))
        }
        #expect(throws: EditingError.pageNotFound(id: "nope")) {
            try document.apply(.deletePage(EditOperation.DeletePage(pageID: "nope")))
        }
        #expect(throws: EditingError.componentHasInstances(componentID: "comp1", instanceIDs: ["inst1"])) {
            try document.apply(.deletePage(EditOperation.DeletePage(pageID: "pgTwo")))
        }
        #expect(throws: EditingError.pageWithParent(pageID: "pgTwo", parentID: "frm01")) {
            try document.apply(.moveNode(EditOperation.MoveNode(nodeID: "rect1", newParentID: "frm01", pageID: "pgTwo")))
        }
        #expect(document.materialize() == original)
        #expect(document.strandedInstances(deletingPage: "pgTwo") == ["inst1"])
        let single = EditableDocument(from: PenDocument(version: "2.26", children: []))
        #expect(throws: EditingError.lastPage(id: PenPage.defaultID)) {
            try single.apply(.deletePage(EditOperation.DeletePage(pageID: PenPage.defaultID)))
        }
    }

    @Test("A page revision moves with an edit on the page, and no other page's does")
    func pageRevisions() throws {
        let document = try EditableDocument(from: Self.document())
        let (one, two) = (document.revision(of: "pgOne"), document.revision(of: "pgTwo"))
        let board = document.revision(of: "rect1")
        try document.apply(.setProperties(EditOperation.SetProperties(nodeID: "rect1", properties: ["common.name": "n"])))
        #expect(document.revision(of: "pgOne") != one)
        #expect(document.revision(of: "pgTwo") == two)
        #expect(document.revision(of: "rect1") != board)
        let renamed = document.revision(of: "rect1")
        try document.apply(.moveNode(EditOperation.MoveNode(nodeID: "rect1", pageID: "pgTwo")))
        #expect(document.revision(of: "rect1") == renamed)
        #expect(document.revision(of: "pgTwo") != two)
    }

    @Test("Undo keeps a page another author has since edited")
    func undoInsertKeepsOthersWork() throws {
        let session = try Self.session()
        try session.submit(.local(LocalEdit(operations: [Self.cases[0].0])))
        var edited = session.document.materialize()
        edited.pages[1].children.append(
            PenNode(id: "bo001", common: PenNodeCommon(), kind: .rectangle(PenNode.RectangleData()))
        )
        // A peer's write, stamped as theirs.
        session.ledger.stamp([.page(id: "pgNew", field: .name)], by: Author(name: "bo", peerID: PeerID(rawValue: "bo")), at: 99)
        let change = try session.submit(.undo)
        #expect(!change.kept.isEmpty)
        #expect(session.document.page(id: "pgNew") != nil)
    }

    @Test("Undo never deletes the only page; it reports it")
    func undoNeverDeletesTheOnlyPage() throws {
        let session = DocumentSession(
            document: PenDocument(version: "2.26", children: []),
            author: Author(name: "ana", peerID: PeerID(rawValue: "ana"))
        )
        try session.submit(.local(LocalEdit(operations: [.insertPage(EditOperation.InsertPage(page: PenPage(id: "pgNew")))])))
        let other = Author(name: "bo", peerID: PeerID(rawValue: "bo"))
        var pending = PendingChange(logsActivity: false)
        try session.apply(.deletePage(EditOperation.DeletePage(pageID: PenPage.defaultID)), into: &pending)
        _ = session.commit(pending, origin: .file, isUndoable: false, by: other)
        let change = try session.submit(.undo)
        #expect(change.unrestored == [.page(id: "pgNew", field: .existence)])
        #expect(session.document.pages.map(\.id) == ["pgNew"])
    }

    @Test("A collaborative document refuses page operations and, with several pages, every edit and peer")
    func collaborationRefuses() throws {
        let several = try EditableDocument(from: Self.document(), peerID: PeerID(rawValue: "ana"))
        let rename = EditOperation.setProperties(EditOperation.SetProperties(nodeID: "rect1", properties: ["common.name": "n"]))
        #expect(throws: EditingError.pageCollaborationUnsupported) { _ = try several.applyLocal(rename) }
        let transfer = try #require(several.stateTransfer())
        #expect(throws: RemoteInputError.multiplePagesUnsupported(pages: 3)) { try transfer.validate() }

        let one = EditableDocument(from: PenDocument(version: "2.26", children: []), peerID: PeerID(rawValue: "ana"))
        for operation in [Self.cases[0].0, .updatePage(EditOperation.UpdatePage(pageID: PenPage.defaultID, name: "n", extras: PenExtras()))] {
            #expect(throws: EditingError.pageCollaborationUnsupported) { _ = try one.applyLocal(operation) }
            #expect(throws: EditingError.pageCollaborationUnsupported) { try one.apply(operation) }
        }
    }
}
