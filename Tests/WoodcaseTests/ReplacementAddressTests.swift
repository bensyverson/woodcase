//
//  ReplacementAddressTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// The address of a node an instance *replaces* through its `descendants` map.
///
/// `instances-fills.pen` gives `Swapper` (`Swp01`, an instance of `Row`) a
/// `descendants` entry that swaps `Row`'s text `Pin01` for a whole `type: ref` node
/// placing `Chip`. The expansion draws a `Chip` there, and `get --instances` lists it as
/// `Swp01/Pin01`, so that address — and the addresses inside it — have to read and write
/// the replacement, as a slot fill's do (`InjectedAddressTests`).
@MainActor
struct ReplacementAddressTests {
    // MARK: - Fixture

    private func document() throws -> EditableDocument {
        let url = try #require(Bundle.module.url(
            forResource: "instances-fills", withExtension: "pen", subdirectory: "Fixtures"
        ))
        return try EditableDocument(from: PenParser.parse(contentsOf: url))
    }

    private func override(_ address: String, _ props: [String: AnyCodable]) throws -> BatchOperation {
        try .override(BatchOperation.OverrideOp(target: #require(NodeAddress(address)), props: props))
    }

    // MARK: - Reading

    @Test("The replacement's address finds the instance the expansion draws there")
    func replacementLooksUpAsTheInstance() throws {
        let doc = try document()

        let found = try NodeLookup.find("Swp01/Pin01", in: doc, expanding: false)

        #expect(found.address == "Swp01/Pin01")
        #expect(found.node.id == "Swp01/Pin01/Cmp01")
        #expect(found.nodeRevision == doc.revision(of: "Swp01"))
    }

    @Test("The replacement's expanded id is its component root under its address")
    func replacementExpandedID() throws {
        let doc = try document()

        let resolved = try doc.resolve("Swp01/Pin01")

        #expect(doc.expandedID(of: resolved) == "Swp01/Pin01/Cmp01")
    }

    @Test("A node inside the replacing instance resolves and reads as drawn")
    func nodeInsideTheReplacementResolves() throws {
        let doc = try document()

        #expect(try doc.resolve("Swp01/Pin01/Lbl01")
            == .instanceDescendant(refID: "Swp01", descendantKey: "Pin01/Lbl01"))
        let label = try NodeLookup.find("Swp01/Pin01/Lbl01", in: doc, expanding: false)
        #expect(label.node.id == "Swp01/Pin01/Lbl01")
        guard case let .text(text) = label.node.kind else {
            Issue.record("expected the Chip's text, got \(label.node.kind.typeName)")
            return
        }
        #expect(text.content == .literal("chip"))
    }

    @Test("tree --expand lists the replacing instance, not the node it replaced")
    func treeListsTheReplacement() throws {
        let doc = try document()

        let rows = try TreeView.rows(of: doc, root: "Swp01", expandInstances: true)

        #expect(rows.map(\.id) == ["Swp01", "Swp01/Pin01", "Swp01/Pin01/Lbl01"])
        #expect(rows.first { $0.id == "Swp01/Pin01" }?.type == "ref")
        #expect(rows.first { $0.id == "Swp01/Pin01" }?.isInstance == true)
    }

    @Test("The replacement is a legal tree root, and expands")
    func replacementIsATreeRoot() throws {
        let doc = try document()

        let rows = try TreeView.rows(of: doc, root: "Swp01/Pin01", expandInstances: true)

        #expect(rows.map(\.id) == ["Swp01/Pin01", "Swp01/Pin01/Lbl01"])
    }

    @Test("Every id tree --expand prints resolves back to that same id")
    func everyPrintedIDRoundTrips() throws {
        let doc = try document()
        let rows = try TreeView.rows(of: doc, root: "Brd01", expandInstances: true)
        #expect(rows.contains { $0.id == "Swp01/Pin01/Lbl01" })
        for row in rows where row.id.contains(NodeAddress.separator) {
            let resolved = try doc.resolve(row.id)
            #expect(resolved.address == row.id, "\(row.id) resolved to \(resolved.address)")
        }
    }

    @Test("The replacement is named as it is drawn, unnamed here, and that path resolves back to it")
    func namePathRoundTrips() throws {
        let doc = try document()
        let resolved = ResolvedNodeAddress.instanceDescendant(refID: "Swp01", descendantKey: "Pin01")

        // The entry names no `name`, and a replacement keeps nothing of the node it
        // replaces but its id — so the stored text's name `Pin` is not this node's.
        #expect(doc.namePath(of: resolved) == "Board/Swapper/#Pin01")
        #expect(try doc.resolve(doc.namePath(of: resolved)) == resolved)
        #expect(try doc.resolve(doc.address(of: resolved)) == resolved)
    }

    // MARK: - Writing

    @Test("A write to the replacement lands on the replacement, which stays one")
    func writeToTheReplacement() throws {
        let doc = try document()

        _ = try BatchApplier.applyOne(override("Swp01/Pin01", ["opacity": .double(0.5)]), to: doc)

        let found = try NodeLookup.find("Swp01/Pin01", in: doc, expanding: false)
        #expect(found.node.id == "Swp01/Pin01/Cmp01")
        #expect(found.node.common.opacity == .literal(0.5))
    }

    @Test("A write inside the replacing instance draws")
    func writeInsideTheReplacement() throws {
        let doc = try document()

        _ = try BatchApplier.applyOne(override("Swp01/Pin01/Lbl01", ["content": .string("Hi")]), to: doc)

        let rows = try TreeView.rows(of: doc, root: "Swp01", expandInstances: true, properties: ["kind.content"])
        #expect(rows.first { $0.id == "Swp01/Pin01/Lbl01" }?.properties?["kind.content"] == .string("Hi"))
    }
}
