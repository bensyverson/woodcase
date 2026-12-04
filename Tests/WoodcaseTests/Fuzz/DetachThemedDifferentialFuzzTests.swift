//
//  DetachThemedDifferentialFuzzTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A document with no variants draws the same under every theme, so a delete planned under a
/// theme must leave the bytes of the one planned under none, keep every invariant of
/// ``DetachDeleteFuzzTests``, and undo to the document it started from.
///
/// Every component is deleted once per document, over the documents of
/// ``DetachDeleteFuzzTests``; `WOODCASE_FUZZ_SEEDS` widens the seed count.
@MainActor
struct DetachThemedDifferentialFuzzTests {
    private typealias Fixture = RepointDetachFixture

    private static let seedCount: Int = ProcessInfo.processInfo.environment["WOODCASE_FUZZ_SEEDS"].flatMap(Int.init) ?? 25

    /// What a delete of one component under one theme leaves, or why it breaks an invariant.
    private static func run(_ text: String, deleting target: String, theme: [String: String]) throws -> (bytes: String, broken: [String]) {
        let document = try Fixture.editable(text)
        guard let plan = try? EditPlanner.planDelete(
            nodeIDs: [target], components: .detach, in: document, layout: SlotScreenFixture.layout(of: document), theme: theme
        ) else { return ("refused", []) }
        var broken: [String] = []
        var inverses: [[EditOperation]] = []
        let before = try Fixture.encoded(document)
        for operation in plan.operations {
            try inverses.append(document.prepareInverse(of: operation))
            try document.apply(operation)
        }
        let bytes = try Fixture.encoded(document)
        if try !Fixture.duplicateIDs(document).isEmpty {
            broken.append("ids twice")
        }
        if try DocumentLinter.findings(in: document).contains(where: { $0.check == .overrideTargetNotFound }) {
            broken.append("a key names nothing")
        }
        for step in inverses.reversed().flatMap(\.self) {
            try document.apply(step)
        }
        if try Fixture.encoded(document) != before {
            broken.append("undo differs")
        }
        return (bytes, broken)
    }

    @Test("A themed delete plan equals the unthemed one over documents without variants")
    func differential() throws {
        var compared = 0
        var failures: [String] = []
        for seed in 1 ... UInt64(Self.seedCount) {
            let text = DetachDeleteFuzzTests.json(seed: seed)
            guard let probe = try? Fixture.editable(text), let drawn = try? Fixture.drawings(probe), !drawn.isEmpty,
                  (try? Fixture.duplicateIDs(probe))?.isEmpty == true,
                  (try? DocumentLinter.findings(in: probe))?.contains(where: { $0.check == .overrideTargetNotFound }) == false
            else { continue }
            // Box, the slot component, is left out as in DetachDeleteFuzzTests.
            for target in probe.nodes.values.filter({ $0.isComponentDefinition && $0.id != "Box" }).map(\.id).sorted() {
                let plain = try Self.run(text, deleting: target, theme: [:])
                let themed = try Self.run(text, deleting: target, theme: ["m": "loose"])
                compared += 1
                if plain.bytes != themed.bytes {
                    failures.append("seed \(seed) \(target): the themed plan writes other bytes")
                }
                for reason in plain.broken + themed.broken {
                    failures.append("seed \(seed) \(target): \(reason)")
                }
            }
        }
        #expect(compared > 0)
        #expect(failures.isEmpty, Comment(rawValue: failures.prefix(10).joined(separator: "; ")))
    }
}
