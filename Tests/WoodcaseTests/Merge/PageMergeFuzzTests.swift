//
//  PageMergeFuzzTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// ``DocumentMerge`` under seeded random edits of a three-page document, both sides
/// drawing from ``RandomEditGenerator``'s page set: the merge's operations apply, satisfy
/// ``MergeOracle``, come back empty on a second merge, and with ours left as the base
/// reproduce theirs.
///
/// `WOODCASE_FUZZ_SEEDS` widens the sweep, as for ``DocumentMergeFuzzTests``.
@MainActor
struct PageMergeFuzzTests {
    /// How many operations each side draws.
    nonisolated static let operationsPerSide = 30

    /// The extended sweep's seeds, none when `WOODCASE_FUZZ_SEEDS` is unset.
    nonisolated static let extendedSeeds = DocumentMergeFuzzTests.extendedSeeds

    private static func copy(_ document: EditableDocument) -> EditableDocument {
        EditableDocument(from: document.materialize())
    }

    private static func written(_ document: EditableDocument) -> Data? {
        try? PenParser.encodeCanonical(document.materialize())
    }

    /// The three-page proof fixture without its ref to a variants set: the generator can
    /// retype the set, and a merge writes a ref's overrides before it retypes a node to
    /// a leaf, on one page as on several. That is its own issue, not the page merge's.
    private static func base() throws -> EditableDocument {
        let document = try EditableDocument(from: PageProofFixture.document())
        try document.apply(.deleteNode(EditOperation.DeleteNode(nodeID: "vref1")))
        return document
    }

    private static func edit(_ document: EditableDocument, with generator: inout RandomEditGenerator, label: String) {
        for index in 0 ..< operationsPerSide {
            guard let operation = generator.pageOperation(for: document, label: label, index: index) else { continue }
            _ = try? document.apply(operation)
        }
    }

    private static func applying(_ operations: [EditOperation], to document: EditableDocument, seed: UInt64) -> EditableDocument? {
        let result = copy(document)
        for (index, operation) in operations.enumerated() {
            do {
                try result.allowingComponentLoops { try result.apply(operation) }
            } catch {
                Issue.record("seed \(seed): operation \(index) of \(operations.count) refused — \(error)\n\(operation)")
                return nil
            }
        }
        return result
    }

    private static func check(seed: UInt64) throws {
        let base = try Self.base()
        var generator = RandomEditGenerator(seed: seed)
        // Odd seeds give both sides one label, so both mint the same ids.
        let labels = seed % 2 == 1 ? ("X", "X") : ("O", "T")
        let ours = copy(base)
        edit(ours, with: &generator, label: labels.0)
        let theirs = copy(base)
        edit(theirs, with: &generator, label: labels.1)

        let result = DocumentMerge.merge(base: base, ours: ours, theirs: theirs)
        guard let merged = applying(result.operations, to: ours, seed: seed) else { return }
        let violations = MergeOracle(base: base, ours: ours, theirs: theirs, merged: merged, result: result).violations()
        #expect(violations.isEmpty, "seed \(seed):\n\(violations.joined(separator: "\n"))")
        #expect(result.keepsLocalChanges == (written(merged) != written(theirs)), "seed \(seed)")
        let ids = merged.pages.map(\.id) + Array(merged.nodes.keys)
        #expect(Set(ids).count == ids.count, "seed \(seed): an id is held twice")
        #expect(Set(merged.allRootIDs.flatMap(merged.descendantIDs(of:))) == Set(merged.nodes.keys), "seed \(seed)")
        let again = DocumentMerge.merge(base: base, ours: merged, theirs: theirs)
        #expect(again.operations.isEmpty, "seed \(seed): a second merge emitted \(again.operations)")

        let taken = DocumentMerge.merge(base: base, ours: copy(base), theirs: theirs)
        #expect(taken.conflicts.isEmpty, "seed \(seed): \(taken.conflicts)")
        guard let reached = applying(taken.operations, to: base, seed: seed) else { return }
        #expect(written(reached) == written(theirs), "seed \(seed): ours unchanged")
    }

    @Test("Seeded page merges apply, satisfy the oracle and settle", arguments: DocumentMergeFuzzTests.seeds + [4, 6, 7, 9, 10, 11, 12, 14])
    func seeded(seed: UInt64) throws {
        try Self.check(seed: seed)
    }

    @Test(
        "Extended page sweep",
        .enabled(if: !extendedSeeds.isEmpty, "Set WOODCASE_FUZZ_SEEDS to run the extended sweep."),
        arguments: extendedSeeds
    )
    func extended(seed: UInt64) throws {
        try Self.check(seed: seed)
    }
}
