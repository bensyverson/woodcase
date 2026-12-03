//
//  MultiPageMergeTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A three-way merge has no operation that changes a page, so a merge that would leave
/// the other side's pages behind refuses instead of losing them. A session takes the
/// file's pages itself and merges the first page as usual, and a replica joining a
/// session gets every page.
@MainActor
struct MultiPageMergeTests {
    private static func document(parts: String = "Parts", boxName: String = "Box", extraPage: Bool = true) throws -> PenDocument {
        let second = extraPage
            ? #",{"type":"page","id":"pgTwo","name":"\#(parts)","children":[{"id":"comp1","type":"frame","name":"Chip"}]}"#
            : ""
        return try PenParser.parse(#"""
        {"version":"2.26","children":[{"type":"page","id":"pgOne","name":"Home","children":[
          {"id":"rect1","type":"rectangle","name":"\#(boxName)","width":50,"height":50}]}\#(second)]}
        """#)
    }

    @Test("A merge whose other pages the external side changed applies nothing and says why", arguments: [
        ("Renamed", true), ("Parts", false),
    ])
    func refusesChangedPages(parts: String, extraPage: Bool) throws {
        let base = try EditableDocument(from: Self.document())
        let theirs = try EditableDocument(from: Self.document(parts: parts, boxName: "Moved", extraPage: extraPage))

        let result = DocumentMerge.merge(base: base, ours: base, theirs: theirs)

        #expect(result.operations.isEmpty)
        #expect(result.keepsLocalChanges)
        #expect(result.conflicts.map(\.kind) == [.pagesNotMerged])
    }

    @Test("A single-page file that gained a page is refused too, rather than merged without it")
    func refusesGainedPage() throws {
        let base = try EditableDocument(from: Self.document(extraPage: false))
        let theirs = try EditableDocument(from: Self.document(boxName: "Moved"))

        let result = DocumentMerge.merge(base: base, ours: base, theirs: theirs)

        #expect(result.operations.isEmpty)
        #expect(result.conflicts.map(\.kind) == [.pagesNotMerged])
    }

    @Test("A direct merge of documents of several pages applies nothing, even for a first-page edit")
    func refusesFirstPageEdit() throws {
        let base = try EditableDocument(from: Self.document())
        let theirs = try EditableDocument(from: Self.document(boxName: "Moved"))

        let result = DocumentMerge.merge(base: base, ours: base, theirs: theirs)

        #expect(result.operations.isEmpty)
        #expect(result.conflicts.map(\.kind) == [.pagesNotMerged])
    }

    @Test("A synced session takes a file of several pages")
    func sessionMerges() throws {
        let session = try DocumentSession(
            document: Self.document(), author: Author(name: "ben", peerID: PeerID(rawValue: "p")),
            merger: .threeWay
        )

        let change = try session.commitFile(Self.document(parts: "Renamed", boxName: "Moved"), author: nil)

        #expect(change.conflicts.isEmpty)
        let merged = session.document.materialize()
        #expect(merged.pages.map(\.name) == ["Home", "Renamed"])
        #expect(merged.firstPageChildren.first?.common.name == "Moved")
    }

    @Test("A replica cannot join a document of several pages yet")
    func joiningRefused() throws {
        let donor = try EditableDocument(from: Self.document(), peerID: PeerID(rawValue: "a"))
        let transfer = try #require(donor.stateTransfer())
        let data = try JSONEncoder().encode(transfer)

        let received = try JSONDecoder().decode(CRDTStateTransfer.self, from: data)

        #expect(throws: RemoteInputError.multiplePagesUnsupported(pages: 2)) {
            _ = try EditableDocument(joining: received, peerID: PeerID(rawValue: "b"))
        }
    }
}
