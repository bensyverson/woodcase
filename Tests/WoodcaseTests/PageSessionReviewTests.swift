//
//  PageSessionReviewTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A session over a document with pages: following its file, undoing, and joining.
@MainActor
struct PageSessionReviewTests {
    private static func file(
        _ pages: [(id: String, name: String, nodes: String)], variables: String = ""
    ) throws -> PenDocument {
        let json = pages.map { #"{"type":"page","id":"\#($0.id)","name":"\#($0.name)","children":[\#($0.nodes)]}"# }
        return try PenParser.parse(Data(
            #"{"version":"2.26",\#(variables)"children":[\#(json.joined(separator: ","))]}"#.utf8
        ))
    }

    private static let rect = #"{"id":"rect1","type":"rectangle","width":5,"height":5}"#
    private static let frame = #"{"id":"frm01","type":"frame","width":5,"height":5,"children":[{"id":"deep1","type":"rectangle","width":1,"height":1}]}"#
    private static let author = Author(name: "ana", peerID: PeerID(rawValue: "ana"))

    private static func session(_ document: PenDocument, collaborative: Bool = false) -> DocumentSession {
        DocumentSession(document: document, author: author, collaborative: collaborative, merger: .threeWay)
    }

    private static func twoPages() throws -> PenDocument {
        try file([("pgOne", "Home", rect), ("pgTwo", "Parts", frame)])
    }

    private static func rename(_ nodeID: String, _ name: String) -> EditOperation {
        .setProperties(EditOperation.SetProperties(nodeID: nodeID, properties: ["common.name": .string(name)]))
    }

    private static func renamePage(_ id: String, _ name: String) -> EditOperation {
        .updatePage(EditOperation.UpdatePage(pageID: id, name: name, extras: PenExtras()))
    }

    @Test("A file taken whole names the document members that changed")
    func replacementNamesDocumentMembers() throws {
        let session = try Self.session(Self.file([("pgOne", "Home", Self.rect)]))
        let after = try Self.file(
            [("pgOne", "Home", Self.rect), ("pgTwo", "Parts", Self.frame)],
            variables: #""variables":{"gap":{"type":"number","value":4}},"#
        )

        let change = try session.commitFile(after, author: nil)

        #expect(change.invalidation.documentLevel.contains(.variable("gap")))
        #expect(change.invalidation.documentLevel.contains(.pageList))
    }

    @Test("A file of several pages that holds exactly the document leaves the session in sync")
    func fileAgreeingWithDocument() throws {
        let session = try Self.session(Self.twoPages())
        try session.submit(.local(LocalEdit(operations: [.deletePage(EditOperation.DeletePage(pageID: "pgTwo"))])))
        let written = session.document.materialize()

        let change = try session.commitFile(written, author: nil)

        #expect(change.conflicts.isEmpty)
        #expect(!session.hasUnsyncedChanges)
        #expect(session.syncedRevision == session.document.documentRevision)
        #expect(session.canUndo)
    }

    @Test("A refused follow leaves a file of several pages unapplied again when it changes again")
    func refusedTwice() throws {
        let session = try Self.session(Self.file([("pgOne", "Home", Self.rect)]), collaborative: true)
        try session.submit(.local(LocalEdit(operations: [Self.rename("rect1", "Mine")])))
        let base = session.syncedRevision

        try session.submit(.file(Self.twoPages(), author: nil))
        let again = try session.commitFile(
            Self.file([("pgOne", "Home", Self.rect), ("pgTwo", "Other", "")]), author: nil
        )

        #expect(again.conflicts.map(\.kind) == [.pagesNotMerged])
        #expect(session.syncedRevision == base)

        let back = try session.commitFile(Self.file([("pgOne", "Home", Self.rect)]), author: nil)
        #expect(back.conflicts.isEmpty)
        #expect(session.document.nodes["rect1"]?.common.name == "Mine")
        #expect(session.hasUnsyncedChanges)
    }

    @Test("An edit deep on page two moves the document revision")
    func deepEditMovesRevision() throws {
        let session = try Self.session(Self.twoPages())
        let before = session.document.documentRevision

        try session.submit(.local(LocalEdit(operations: [Self.rename("deep1", "Deep")])))

        #expect(session.document.documentRevision != before)
        #expect(session.document.documentRevision == EditableDocument(from: session.document.materialize()).documentRevision)
    }

    @Test("Undoing a page rename after sharing reports it, and undo goes on")
    func undoPageEditAfterSharing() throws {
        let session = try Self.session(Self.file([("pgOne", "Home", Self.rect)]))
        try session.submit(.local(LocalEdit(operations: [Self.rename("rect1", "Mine")])))
        try session.submit(.local(LocalEdit(operations: [Self.renamePage("pgOne", "Renamed")])))
        session.makeCollaborative()

        let first = try session.submit(.undo)

        #expect(first.unrestored == [.page(id: "pgOne", field: .name)])
        #expect(first.applied.isEmpty)
        #expect(session.document.pages[0].name == "Renamed")
        try session.submit(.undo)
        #expect(session.document.nodes["rect1"]?.common.name == nil)
    }

    @Test("Redoing a page rename after sharing reports it")
    func redoPageEditAfterSharing() throws {
        let session = try Self.session(Self.file([("pgOne", "Home", Self.rect)]))
        try session.submit(.local(LocalEdit(operations: [Self.renamePage("pgOne", "Renamed")])))
        try session.submit(.undo)
        session.makeCollaborative()

        let change = try session.submit(.redo)

        #expect(change.unrestored == [.page(id: "pgOne", field: .name)])
        #expect(session.document.pages[0].name == "Home")
        #expect(!session.canRedo)
    }

    @Test("Undoing an edit after sharing a document of several pages reports it")
    func undoAfterSharingSeveralPages() throws {
        let session = try Self.session(Self.twoPages())
        try session.submit(.local(LocalEdit(operations: [Self.rename("rect1", "Mine")])))
        session.makeCollaborative()

        let change = try session.submit(.undo)

        #expect(change.unrestored == [.property(node: "rect1", path: "common.name")])
        #expect(session.document.nodes["rect1"]?.common.name == "Mine")
        #expect(!session.canUndo)
    }

    @Test("Undoing a page insert that left the only page reports it")
    func undoInsertOfOnlyPage() throws {
        let session = try Self.session(Self.file([("pgOne", "Home", "")]))
        try session.submit(.local(LocalEdit(operations: [
            .insertPage(EditOperation.InsertPage(page: PenPage(id: "pgNew", name: "New"))),
        ])))
        try session.submit(.local(LocalEdit(
            operations: [.deletePage(EditOperation.DeletePage(pageID: "pgOne"))], undoGroup: .none
        )))

        let change = try session.submit(.undo)

        #expect(change.unrestored == [.page(id: "pgNew", field: .existence)])
        #expect(session.document.pages.map(\.id) == ["pgNew"])
    }

    @Test("A shared session whose file holds exactly its document is in sync, pages and all")
    func sharedFileAgreeingWithDocument() throws {
        let session = try Self.session(Self.file([("pgOne", "Home", Self.rect)]))
        try session.submit(.local(LocalEdit(operations: [
            .insertPage(EditOperation.InsertPage(page: PenPage(id: "pgNew", name: "New"))),
        ])))
        let written = session.document.materialize()
        session.makeCollaborative()

        let change = try session.commitFile(written, author: nil)

        #expect(change.conflicts.isEmpty)
        #expect(!session.hasUnsyncedChanges)
    }

    @Test("A session joined over a file of several pages never saves its one page over it")
    func joinOverPagesSave() async throws {
        let fixture = try SaveFixture()
        defer { fixture.remove() }
        let url = fixture.directory.appendingPathComponent("pages.pen")
        // A file of several pages, written as another tool would.
        try PenParser.encodeCanonical(Self.twoPages()).write(to: url)
        let donor = try Self.session(Self.file([("pgOne", "Home", Self.rect)]), collaborative: true)
        let transfer = try #require(donor.document.stateTransfer())
        let joined = try DocumentSession(
            joining: transfer, author: Author(name: "bo", peerID: PeerID(rawValue: "bo")),
            file: url, synced: PenParser.parse(contentsOf: url), merger: .threeWay
        )

        await #expect(throws: (any Error).self) {
            try await PenFileTransaction.save(joined.snapshot(), changes: [], to: url, log: fixture.log)
        }

        #expect(try PenParser.parse(contentsOf: url).pages.count == 2)
    }

    @Test("woodcase undo takes back an app's saved page rename")
    func activityUndoOfPageRename() async throws {
        let fixture = try SaveFixture()
        defer { fixture.remove() }
        let url = try fixture.copy()
        let session = try Self.session(PenParser.parse(contentsOf: url))
        session.retarget(to: url)
        let page = session.document.pages[0]
        let change = try session.submit(.local(LocalEdit(operations: [Self.renamePage(page.id, "Renamed")])))
        let outcome = try await PenFileTransaction.save(session.snapshot(), changes: [change], to: url, log: fixture.log)
        #expect(outcome == .wrote)

        let result = try await PenFileTransaction.run(at: url, identity: "ana", log: fixture.log) { document, recorder in
            try ActivityUndo.reverse(in: document, through: recorder, editing: url, log: fixture.log, identity: "ana")
        }.value

        #expect(result.undone.count == 1)
        #expect(try PenParser.parse(contentsOf: url).pages[0].name == page.name)
        #expect(change.activity.map(\.nodes) == [[page.id]])
        #expect(change.activity.map(\.paths) == [["Renamed"]])
    }
}
