//
//  PageUndoGuardTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// What stops a session's undo of page work, and where an undone page or board lands
/// when others have moved things since.
@MainActor
struct PageUndoGuardTests {
    private static let ben = Author(name: "bo", peerID: PeerID(rawValue: "bo"))

    private static func session() throws -> DocumentSession {
        try DocumentSession(document: PageProofFixture.document(), author: Author(name: "ana", peerID: PeerID(rawValue: "ana")))
    }

    private static func edit(_ session: DocumentSession, _ operation: EditOperation, group: UndoGroup = .new) throws {
        try session.submit(.local(LocalEdit(operations: [operation], undoGroup: group)))
    }

    /// Applies an operation as another author's write.
    private static func foreign(_ session: DocumentSession, _ operation: EditOperation) throws {
        var pending = PendingChange(logsActivity: false)
        try session.apply(operation, into: &pending)
        _ = session.commit(pending, origin: .file, isUndoable: false, by: ben)
    }

    private static func movePage(_ id: String, to index: Int) -> EditOperation {
        .movePage(EditOperation.MovePage(pageID: id, index: index))
    }

    private static func rename(_ id: String, _ name: String, extras: PenExtras = PenExtras()) -> EditOperation {
        .updatePage(EditOperation.UpdatePage(pageID: id, name: name, extras: extras))
    }

    private static func deletePage(_ id: String, _ instances: EditOperation.DeleteNode.Instances = .refuse) -> EditOperation {
        .deletePage(EditOperation.DeletePage(pageID: id, instances: instances))
    }

    private static let gone = ChangeKey.page(id: "pgSix", field: .existence)

    private static func order(_ session: DocumentSession) -> [String] {
        session.document.pages.map(\.id)
    }

    // MARK: - Moving a page

    @Test("Undoing a page move keeps another author's later move of that page")
    func movePageKeepsTheirs() throws {
        let session = try Self.session()
        try Self.edit(session, Self.movePage("pgSix", to: 0))
        try Self.foreign(session, Self.movePage("pgSix", to: 1))

        let change = try session.submit(.undo)

        #expect(change.kept.map(\.key) == [.page(id: "pgSix", field: .order)])
        #expect(Self.order(session) == ["pgOne", "pgSix", "pgTwo"])
    }

    @Test("Undoing a move of a page another author deleted credits them")
    func movePageDeletedByOther() throws {
        let session = try Self.session()
        try Self.edit(session, Self.movePage("pgSix", to: 0))
        try Self.foreign(session, Self.deletePage("pgSix"))

        let change = try session.submit(.undo)

        #expect(change.kept.contains { $0.key == Self.gone && $0.author == Self.ben })
        #expect(Self.order(session) == ["pgOne", "pgTwo"])
    }

    @Test("Undoing a move of a page that is gone reports it")
    func movePageGone() throws {
        let session = try Self.session()
        try Self.edit(session, Self.movePage("pgSix", to: 0))
        try Self.edit(session, Self.deletePage("pgSix"), group: .none)

        let change = try session.submit(.undo)

        #expect(change.unrestored == [Self.gone])
        #expect(Self.order(session) == ["pgOne", "pgTwo"])
    }

    // MARK: - Updating a page

    @Test("Undoing a rename keeps another author's later name")
    func updateKeepsTheirs() throws {
        let session = try Self.session()
        try Self.edit(session, Self.rename("pgOne", "Ana"))
        try Self.foreign(session, Self.rename("pgOne", "Bo"))

        let change = try session.submit(.undo)

        #expect(change.kept.map(\.key) == [.page(id: "pgOne", field: .name)])
        #expect(session.document.page(id: "pgOne")?.name == "Bo")
    }

    @Test("Undoing a header write restores the field nobody else wrote")
    func updateRestoresTheOtherField() throws {
        let session = try Self.session()
        let mine = PenExtras(["zz": .int(1)])
        try Self.edit(session, Self.rename("pgOne", "Ana", extras: mine))
        try Self.foreign(session, Self.rename("pgOne", "Bo", extras: mine))

        let change = try session.submit(.undo)

        #expect(change.kept.map(\.key) == [.page(id: "pgOne", field: .name)])
        #expect(session.document.page(id: "pgOne")?.name == "Bo")
        #expect(session.document.page(id: "pgOne")?.extras == PenExtras())
    }

    @Test("Undoing a rename of a page that is gone reports it")
    func updatePageGone() throws {
        let session = try Self.session()
        try Self.edit(session, Self.rename("pgSix", "Ana"))
        try Self.edit(session, Self.deletePage("pgSix"), group: .none)

        let change = try session.submit(.undo)

        #expect(change.unrestored == [Self.gone])
        #expect(Self.order(session) == ["pgOne", "pgTwo"])
    }

    // MARK: - A missing target page

    @Test("Undoing a board's move off a page that is gone never puts it elsewhere")
    func moveBackToMissingPage() throws {
        let session = try Self.session()
        try Self.edit(session, .moveNode(EditOperation.MoveNode(nodeID: "frm01", pageID: "pgOne")))
        try Self.edit(session, Self.deletePage("pgSix"), group: .none)
        let before = session.document.materialize()

        let change = try session.submit(.undo)

        #expect(change.unrestored == [Self.gone])
        #expect(session.document.materialize() == before)
    }

    @Test("Another author's delete of that page is credited to them")
    func moveBackToPageDeletedByOther() throws {
        let session = try Self.session()
        try Self.edit(session, .moveNode(EditOperation.MoveNode(nodeID: "frm01", pageID: "pgOne")))
        try Self.foreign(session, Self.deletePage("pgSix"))

        let change = try session.submit(.undo)

        #expect(change.kept.contains { $0.key == Self.gone && $0.author == Self.ben })
        #expect(session.document.pageID(containing: "frm01") == "pgOne")
    }

    @Test("Undoing a board's delete from a page that is gone leaves it deleted")
    func restoreToMissingPage() throws {
        let session = try Self.session()
        try Self.edit(session, .deleteNode(EditOperation.DeleteNode(nodeID: "frm01")))
        try Self.edit(session, Self.deletePage("pgSix"), group: .none)

        let change = try session.submit(.undo)

        #expect(change.unrestored == [Self.gone])
        #expect(session.document.nodes["frm01"] == nil)
    }

    @Test("Undoing a page delete whose id a node has since taken reports it")
    func pageIDTaken() throws {
        let session = try Self.session()
        try Self.edit(session, Self.deletePage("pgSix"))
        try Self.edit(session, .insertNode(EditOperation.InsertNode(
            node: PenNode(id: "pgSix", common: PenNodeCommon(), kind: .rectangle(PenNode.RectangleData())),
            pageID: "pgOne"
        )), group: .none)

        let change = try session.submit(.undo)

        #expect(change.unrestored == [Self.gone])
        #expect(Self.order(session) == ["pgOne", "pgTwo"])
    }

    // MARK: - Placing back

    @Test("A restored page lands after the page it followed")
    func pageAnchor() throws {
        let session = try Self.session()
        try Self.edit(session, Self.deletePage("pgSix"))
        try Self.foreign(session, .insertPage(EditOperation.InsertPage(page: PenPage(id: "pgBo"), index: 0)))

        try session.submit(.undo)

        #expect(Self.order(session) == ["pgBo", "pgOne", "pgTwo", "pgSix"])
    }

    @Test("A restored page whose anchor is gone takes its old index, clamped")
    func pageAnchorGone() throws {
        let session = try Self.session()
        try Self.edit(session, Self.deletePage("pgSix"))
        try Self.foreign(session, Self.deletePage("pgTwo", .detach))

        try session.submit(.undo)

        #expect(Self.order(session) == ["pgOne", "pgSix"])
    }

    @Test("A restored board ignores an anchor that has moved to another page")
    func boardAnchorOnAnotherPage() throws {
        let session = try Self.session()
        try Self.edit(session, .deleteNode(EditOperation.DeleteNode(nodeID: "inst2")))
        try Self.foreign(session, .moveNode(EditOperation.MoveNode(nodeID: "set01", index: 0, pageID: "pgSix")))

        try session.submit(.undo)

        #expect(session.document.rootIDs(onPage: "pgTwo") == ["comp1", "vref1", "inst2"])
        #expect(session.document.rootIDs(onPage: "pgSix") == ["set01", "frm01"])
    }
}
