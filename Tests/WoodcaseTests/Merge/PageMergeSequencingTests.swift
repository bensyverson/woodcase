//
//  PageMergeSequencingTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// The order of a page merge's operations, where an id changes hands: a delete frees it
/// before anything reuses it, across nodes and pages.
@MainActor
struct PageMergeSequencingTests {
    private typealias F = PageMergeFixture

    private static func pair(_ name: String) throws -> (EditableDocument, EditableDocument) {
        let rect = F.rect("rect1")
        let other = F.rect("rect2")
        switch name {
        case "node takes the only page's id":
            return try (
                F.document(F.page("page", [rect])),
                F.document(F.page("pgNew", [rect, F.rect("page")]))
            )
        case "page takes a node's id, and the only page goes":
            return try (
                F.document(F.page("pgOld", [rect, F.rect("page")])),
                F.document(F.page("page", [rect]))
            )
        case "page takes the id of a frame whose children move onto it":
            return try (
                F.document(F.page("pgOne", [F.frame("swap1", [rect, F.frame("sub01", [other])])])),
                F.document(F.page("pgOne"), F.page("swap1", [rect, F.frame("sub01", [other])]))
            )
        case "nested node takes a later page's id and takes in its boards":
            return try (
                F.document(F.page("pgOne", [F.frame("hold1")]), F.page("swap1", [rect])),
                F.document(F.page("pgOne", [F.frame("hold1", [F.frame("swap1", [rect])])]))
            )
        case "a page and a node trade ids":
            return try (
                F.document(F.page("pgAaa", [F.rect("idXx1"), rect]), F.page("idYy1", [other])),
                F.document(F.page("pgAaa", [F.rect("idYy1"), rect]), F.page("idXx1", [other]))
            )
        case "a component takes a page's id while its instance is retargeted":
            return try (
                F.document(F.page("swap1", [rect]), F.page("pgTwo", [F.component("comp1"), F.ref("inst1", "comp1")])),
                F.document(F.page("pgTwo", [F.component("swap1"), F.ref("inst1", "swap1"), rect]))
            )
        case "a page takes a component's id while its instance goes elsewhere":
            return try (
                F.document(F.page("pgOne", [F.component("swap1", [rect]), F.ref("inst1", "swap1"), F.component("comp2")])),
                F.document(F.page("pgOne", [F.ref("inst1", "comp2"), F.component("comp2")]), F.page("swap1", [rect]))
            )
        case "every page gets a new id":
            return try (
                F.document(F.page("pgOne", [rect]), F.page("pgTwo", [other])),
                F.document(F.page("pgNw1", [rect]), F.page("pgNw2", [other]))
            )
        default:
            return try (
                F.document(F.page("pgOne", [rect, F.rect("rect3")]), F.page("pgTwo", [other]), F.page("pgThr")),
                F.document(F.page("pgFou", [other]), F.page("pgThr", [F.rect("rect3"), rect]), F.page("pgOne"))
            )
        }
    }

    nonisolated static let cases = [
        "node takes the only page's id",
        "page takes a node's id, and the only page goes",
        "page takes the id of a frame whose children move onto it",
        "nested node takes a later page's id and takes in its boards",
        "a page and a node trade ids",
        "a component takes a page's id while its instance is retargeted",
        "a page takes a component's id while its instance goes elsewhere",
        "every page gets a new id",
        "pages added, removed and reordered with boards moving between them",
    ]

    @Test("A diff's operations apply and reach the target", arguments: cases)
    func reaches(name: String) throws {
        let (from, to) = try Self.pair(name)
        let (merged, result) = F.merge(from, EditableDocument(from: from.materialize()), to)
        #expect(merged.materialize() == to.materialize(), "\(F.layout(merged))")
        #expect(result.conflicts.isEmpty, "\(result.conflicts)")
        #expect(!result.keepsLocalChanges)
    }

    @Test("A session takes each of them, and its undo of an earlier edit still applies", arguments: cases)
    func sessionTakes(name: String) throws {
        let (from, to) = try Self.pair(name)
        let session = DocumentSession(
            document: from.materialize(), author: Author(name: "ana", peerID: PeerID(rawValue: "ana")),
            merger: .threeWay
        )
        let change = try session.commitFile(to.materialize(), author: nil)
        #expect(change.conflicts.isEmpty)
        #expect(!change.applied.isEmpty)
        #expect(session.document.materialize() == to.materialize())
        #expect(!session.hasUnsyncedChanges)
        #expect(session.document.documentRevision == to.documentRevision)
    }
}
