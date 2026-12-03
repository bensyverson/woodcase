//
//  PageFileFollowTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// How a session follows a file whose pages changed.
@MainActor
struct PageFileFollowTests {
    private static func file(_ pages: [(id: String, name: String, nodes: String)]) throws -> PenDocument {
        let json = pages.map { #"{"type":"page","id":"\#($0.id)","name":"\#($0.name)","children":[\#($0.nodes)]}"# }
        return try PenParser.parse(Data(#"{"version":"2.26","children":[\#(json.joined(separator: ","))]}"#.utf8))
    }

    private static let rect = #"{"id":"rect1","type":"rectangle","width":5,"height":5}"#
    private static let frame = #"{"id":"frm01","type":"frame","width":5,"height":5}"#

    private static func session(_ document: PenDocument, collaborative: Bool = false) -> DocumentSession {
        DocumentSession(
            document: document, author: Author(name: "ana", peerID: PeerID(rawValue: "ana")),
            collaborative: collaborative, merger: .threeWay
        )
    }

    private static func rename(_ session: DocumentSession) throws {
        try session.submit(.local(LocalEdit(operations: [
            .setProperties(EditOperation.SetProperties(nodeID: "rect1", properties: ["common.name": "Mine"])),
        ])))
    }

    @Test("A synced session merges a file of several pages and keeps its history")
    func merged() throws {
        let before = try Self.file([("pgOne", "Home", Self.rect)])
        let after = try Self.file([("pgOne", "Home", Self.rect), ("pgTwo", "Parts", Self.frame)])
        let session = Self.session(before)
        try Self.rename(session)
        session.noteSynced(session.snapshot())
        session.noteSynced(before, through: session.sequence)

        let change = try session.commitFile(after, author: nil)

        #expect(change.conflicts.isEmpty)
        #expect(change.invalidation.documentLevel.contains(.pageList))
        #expect(change.undoEffect.isEmpty)
        #expect(session.canUndo)
        #expect(session.document.pages.map(\.id) == ["pgOne", "pgTwo"])
    }

    @Test("Unsynced work survives a file that gained a page, and undo takes it back")
    func mergedIntoUnsyncedWork() throws {
        let before = try Self.file([("pgOne", "Home", Self.rect)])
        let after = try Self.file([("pgOne", "Home", Self.rect), ("pgTwo", "Parts", Self.frame)])
        let session = Self.session(before)
        try Self.rename(session)

        let change = try session.commitFile(after, author: nil)

        #expect(change.conflicts.isEmpty)
        #expect(session.document.nodes["rect1"]?.common.name == "Mine")
        #expect(session.document.nodes["frm01"] != nil)
        #expect(session.syncedRevision == EditableDocument(from: after).documentRevision)
        #expect(session.hasUnsyncedChanges)
        try session.submit(.undo)
        #expect(session.document.materialize() == after)
    }

    @Test("Collaborators leave a file of several pages unapplied")
    func refusedWhenShared() throws {
        let before = try Self.file([("pgOne", "Home", Self.rect)])
        let after = try Self.file([("pgOne", "Home", Self.rect), ("pgTwo", "Parts", Self.frame)])
        let session = Self.session(before, collaborative: true)
        let base = session.syncedRevision

        let change = try session.commitFile(after, author: nil)

        #expect(change.conflicts.map(\.kind) == [.pagesNotMerged])
        #expect(change.broadcast.isEmpty)
        #expect(session.document.materialize() == before)
        #expect(session.syncedRevision == base)
        #expect(session.hasUnsyncedChanges)
    }

    @Test("A one-page file's new header is taken when ours is the base's", arguments: ["pgOne", "pgNew"])
    func headerTaken(id: String) throws {
        let before = try Self.file([("pgOne", "Home", "\(Self.rect),\(Self.frame)")])
        let after = try Self.file([(id, "Renamed", "\(Self.rect),\(Self.frame)")])
        let session = Self.session(before)

        let change = try session.commitFile(after, author: nil)

        #expect(change.conflicts.isEmpty)
        #expect(session.document.materialize() == after)
        #expect(!session.hasUnsyncedChanges)
    }

    @Test("A header both sides changed keeps ours and says so")
    func headerConflict() throws {
        let before = try Self.file([("pgOne", "Home", Self.rect)])
        let after = try Self.file([("pgOne", "Theirs", Self.rect)])
        let session = Self.session(before)
        try session.submit(.local(LocalEdit(operations: [
            .updatePage(EditOperation.UpdatePage(pageID: "pgOne", name: "Ours", extras: PenExtras())),
        ])))

        let change = try session.commitFile(after, author: nil)

        #expect(change.conflicts.map(\.subject) == [.pageName(pageID: "pgOne")])
        #expect(session.document.pages[0].name == "Ours")
    }

    @Test("A collaborative session refuses a file that changes a page's header")
    func collaborativeHeader() throws {
        let before = try Self.file([("pgOne", "Home", Self.rect)])
        let after = try Self.file([("pgOne", "Renamed", Self.rect)])
        let session = Self.session(before, collaborative: true)

        let change = try session.commitFile(after, author: nil)

        #expect(change.conflicts.map(\.kind) == [.pagesNotMerged])
        #expect(session.document.materialize() == before)
    }
}
