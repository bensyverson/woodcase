//
//  MultiPageMergeTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A three-way merge takes pages as it takes nodes, and a session following its file
/// does too. A replica cannot hold several pages yet.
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

    @Test("A merge takes the external side's pages, whichever page changed", arguments: [
        ("Renamed", true), ("Parts", false), ("Parts", true),
    ])
    func takesPages(parts: String, extraPage: Bool) throws {
        let base = try EditableDocument(from: Self.document())
        let theirs = try EditableDocument(from: Self.document(parts: parts, boxName: "Moved", extraPage: extraPage))
        let ours = try EditableDocument(from: Self.document())

        let result = DocumentMerge.merge(base: base, ours: ours, theirs: theirs)
        for operation in result.operations {
            try ours.apply(operation)
        }

        #expect(result.conflicts.isEmpty)
        #expect(!result.keepsLocalChanges)
        #expect(ours.materialize() == theirs.materialize())
    }

    @Test("A single-page document gains the page the external side added")
    func takesGainedPage() throws {
        let base = try EditableDocument(from: Self.document(extraPage: false))
        let theirs = try EditableDocument(from: Self.document(boxName: "Moved"))

        for operation in DocumentMerge.diff(from: base, to: theirs) {
            try base.apply(operation)
        }

        #expect(base.materialize() == theirs.materialize())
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
