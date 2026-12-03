//
//  AliasSlotKeyDeleteTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A component that is an alias writes nodes of its own, by filling a slot of the
/// component it names, and Pen applies a key naming one of them (pen CLI 0.3.22,
/// headless, 2026-12-02). A delete therefore counts, and detaches, what is written there.
struct AliasSlotKeyDeleteTests {
    private static let components = """
    {"id": "Shelf", "type": "frame", "children": [
      {"id": "Held", "name": "Held", "type": "frame", "reusable": true, "width": 5, "height": 5}]},
    {"id": "Box", "type": "frame", "reusable": true, "width": 90, "height": 35, "layout": "none", "children": [
      {"id": "Bh", "type": "frame", "slot": [], "width": 90, "height": 35, "layout": "none"}]},
    {"id": "Slot", "type": "frame", "reusable": true, "width": 90, "height": 35, "layout": "none", "children": [
      {"id": "Hole", "type": "frame", "slot": [], "width": 90, "height": 35, "layout": "none"}]},
    {"id": "Ali", "type": "ref", "ref": "Slot", "reusable": true, "descendants": {"Hole": {"children": [
      {"id": "Xx", "type": "frame", "slot": [], "width": 40, "height": 30, "layout": "none"}]}}}
    """

    /// The fill written on a stored instance of the alias, and on one inside a fill.
    private static let uses = [
        """
        {"id": "Use", "type": "ref", "ref": "Ali", "descendants":
          {"Xx": {"children": [{"id": "Kin", "type": "ref", "ref": "Held"}]}}}
        """,
        """
        {"id": "Use", "type": "ref", "ref": "Box", "descendants": {"Bh": {"children": [
          {"id": "Wr", "type": "ref", "ref": "Ali", "descendants":
            {"Xx": {"children": [{"id": "Kin", "type": "ref", "ref": "Held"}]}}}]}}}
        """,
    ]

    private func document(_ use: String) throws -> EditableDocument {
        let json = "{\"version\": \"2.21\", \"children\": [\(Self.components), \(use)]}"
        return try EditableDocument(from: PenParser.parse(Data(json.utf8)))
    }

    private func removal(of id: String) throws -> BatchOperation {
        try .rm(BatchOperation.RemoveOp(target: #require(NodeAddress(id)), components: .detach))
    }

    @Test("A detaching delete detaches and reports an instance written under an alias's own node", arguments: uses)
    func detachesAndReports(use: String) throws {
        let doc = try document(use)

        let result = try BatchApplier.applyOne(removal(of: "Held"), to: doc)

        #expect(doc.nodes["Held"] == nil)
        #expect(doc.instanceIDsInFills(ofComponent: "Held").isEmpty)
        let detached = result.divergences.first { $0.kind == .detachedInstances }
        #expect(detached?.note.contains("Kin") == true, "\(result.divergences)")
    }

    @Test("A detaching delete of a holder detaches an instance written under an alias's own node", arguments: uses)
    func holderDetaches(use: String) throws {
        let doc = try document(use)

        let result = try BatchApplier.applyOne(removal(of: "Shelf"), to: doc)

        #expect(doc.nodes["Shelf"] == nil)
        #expect(doc.instanceIDsInFills(ofComponent: "Held").isEmpty)
        let detached = result.divergences.first { $0.kind == .detachedInstances }
        #expect(detached?.note.contains("Kin") == true, "\(result.divergences)")
    }
}
