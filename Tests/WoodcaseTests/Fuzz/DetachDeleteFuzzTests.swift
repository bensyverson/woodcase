//
//  DetachDeleteFuzzTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Random runs of detaching deletes over documents of nested components, aliases, repoints,
/// replacements and slot fills, each checked for the invariants of
/// ``DetachDeleteInvariantTests``: every page instance draws what it drew, no key names
/// nothing, no id is written twice.
///
/// A few seeds run in the everyday suite. For a wider sweep set `WOODCASE_FUZZ_SEEDS` to a
/// seed count (seeds 20001 onward):
///
/// ```sh
/// WOODCASE_FUZZ_SEEDS=2000 swift test --filter DetachDeleteFuzzTests
/// ```
@MainActor
struct DetachDeleteFuzzTests {
    private typealias Fixture = RepointDetachFixture

    nonisolated static let seeds: [UInt64] = [1, 2, 3, 5, 8, 13, 21, 34]

    nonisolated static let extendedSeeds: [UInt64] = {
        guard let text = ProcessInfo.processInfo.environment["WOODCASE_FUZZ_SEEDS"], let count = Int(text), count > 0 else { return [] }
        return (1 ... count).map { UInt64(20000 + $0) }
    }()

    /// A small deterministic generator (SplitMix64).
    private struct Generator: RandomNumberGenerator {
        var state: UInt64

        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }

        mutating func below(_ count: Int) -> Int {
            Int(next() % UInt64(count))
        }

        mutating func chance(_ percent: Int) -> Bool {
            below(100) < percent
        }
    }

    private static let componentCount = 7

    /// A random document: components `K0…`, each placing earlier ones, some as aliases,
    /// some with a repoint, a replacement or a slot fill; some in a group; and page
    /// instances `U…` keyed through them.
    static func json(seed: UInt64) -> String {
        var rng = Generator(state: seed)
        var next = 0
        func fresh() -> String {
            next += 1
            return "N\(next)x"
        }
        var components: [String] = []
        var inGroup: [Bool] = []
        // Per component, the ids of its own children and which of them are instances: the
        // keys a repoint or a replacement on an instance of it may name.
        var ownIDs: [[String]] = []
        var ownRefs: [[String]] = []
        var isAlias: [Bool] = []
        for index in 0 ..< componentCount {
            let leaf = fresh()
            var children = ["{\"id\": \"\(leaf)\", \"type\": \"text\", \"content\": \"t\(index)\"}"]
            var ids = [leaf]
            var refs: [String] = []
            for _ in 0 ..< rng.below(3) where index > 0 {
                let targetIndex = rng.below(index)
                let target = "K\(targetIndex)"
                let id = fresh()
                ids.append(id)
                let plain = isAlias[targetIndex]
                let form = plain ? 0 : rng.below(5)
                // Only an instance that carries no keys of its own may be repointed, or its
                // keys would name nodes of a component it no longer places.
                if form == 0 || form == 4 {
                    refs.append(id)
                }
                switch form {
                case 0:
                    children.append("{\"id\": \"\(id)\", \"type\": \"ref\", \"ref\": \"\(target)\"}")
                case 1:
                    let other = "K\(rng.below(index))"
                    let key = ownRefs[targetIndex].randomElement(using: &rng) ?? ""
                    children.append("""
                    {"id": "\(id)", "type": "ref", "ref": "\(target)", "descendants": {"\(key)": {"ref": "\(other)"}}}
                    """)
                case 2:
                    let other = "K\(rng.below(index))"
                    children.append("""
                    {"id": "\(id)", "type": "ref", "ref": "Box", "descendants": {"Hol": {"children": [
                      {"id": "\(fresh())", "type": "ref", "ref": "\(other)"}]}}}
                    """)
                case 3:
                    children.append("""
                    {"id": "\(id)", "type": "ref", "ref": "\(target)", "descendants": {"\(ownIDs[targetIndex].randomElement(using: &rng) ?? "")": {"type": "frame", "id": "\(fresh())", "width": 7, "height": 7}}}
                    """)
                default:
                    children.append("{\"id\": \"\(id)\", \"type\": \"ref\", \"ref\": \"\(target)\", \"opacity\": 0.5}")
                }
            }
            let alias = index > 0 && rng.chance(25)
            ownIDs.append(alias ? [] : ids)
            ownRefs.append(alias ? [] : refs)
            isAlias.append(alias)
            if alias {
                components.append("{\"id\": \"K\(index)\", \"type\": \"ref\", \"reusable\": true, \"ref\": \"K\(rng.below(index))\"}")
            } else {
                components.append("""
                {"id": "K\(index)", "type": "frame", "reusable": true, "width": 50, "height": 30, "children": [\(children.joined(separator: ","))]}
                """)
            }
            inGroup.append(rng.chance(50))
        }
        let grouped = components.indices.filter { inGroup[$0] }.map { components[$0] }
        let loose = components.indices.filter { !inGroup[$0] }.map { components[$0] }
        var instances: [String] = []
        for index in 0 ..< 5 {
            instances.append("{\"id\": \"U\(index)\", \"type\": \"ref\", \"ref\": \"K\(rng.below(componentCount))\"}")
        }
        return """
        {"version": "2.26", "children": [
          {"id": "Box", "type": "frame", "reusable": true, "children": [
            {"id": "Hol", "type": "frame", "slot": [], "width": 100, "height": 40}]},
          \((loose + [
              "{\"id\": \"Grp\", \"type\": \"frame\", \"children\": [\(grouped.joined(separator: ","))]}",
          ] + instances).joined(separator: ",\n"))
        ]}
        """
    }

    /// Why a seed's run breaks an invariant, or `nil` when it keeps them all.
    private static func failure(seed: UInt64, collaborative: Bool) -> String? {
        guard let document = try? Fixture.editable(json(seed: seed), collaborative: collaborative),
              let drawn = try? Fixture.drawings(document), !drawn.isEmpty,
              // An instance the expansion leaves unexpanded (nested too deep in fills) draws nothing to keep.
              !drawn.values.contains(where: { $0.contains("\"type\":\"ref\"") })
        else { return nil }
        // A document that starts with a stranded key or a repeated id is not a test of a delete.
        guard (try? Fixture.duplicateIDs(document))?.isEmpty == true,
              (try? DocumentLinter.findings(in: document))?.contains(where: { $0.check == .overrideTargetNotFound }) == false
        else { return nil }
        var rng = Generator(state: seed &* 31 &+ 7)
        var deleted: [String] = []
        for _ in 0 ..< 1 + rng.below(3) {
            let candidates = document.nodes.values.filter { $0.isComponentDefinition && $0.id != "Box" }.map(\.id).sorted()
            guard !candidates.isEmpty else { break }
            let target = candidates[rng.below(candidates.count)]
            do {
                try document.apply(.deleteNode(.init(nodeID: target, instances: .detach)))
                deleted.append(target)
            } catch {
                continue
            }
        }
        guard !deleted.isEmpty else { return nil }
        guard let now = try? Fixture.drawings(document, rootsNamed: { _ in true }),
              let doubled = try? Fixture.duplicateIDs(document),
              let findings = try? DocumentLinter.findings(in: document)
        else { return "unreadable after \(deleted)" }
        var reasons: [String] = []
        for (id, was) in drawn where now[id] != was && (now[id] != nil || !now.values.contains(was)) {
            reasons.append("\(id) draws differently")
        }
        if !doubled.isEmpty {
            reasons.append("ids twice \(doubled)")
        }
        if findings.contains(where: { $0.check == .overrideTargetNotFound }) {
            reasons.append("a key names nothing")
        }
        return reasons.isEmpty ? nil : "seed \(seed) after \(deleted): \(reasons.joined(separator: "; "))"
    }

    @Test("Seeded runs of detaching deletes keep every drawing, key and id", arguments: seeds, [false, true])
    func seeded(seed: UInt64, collaborative: Bool) {
        if let failure = Self.failure(seed: seed, collaborative: collaborative) {
            Issue.record(Comment(rawValue: failure))
        }
    }

    @Test(
        "Extended sweep: WOODCASE_FUZZ_SEEDS seeds of detaching deletes",
        .enabled(if: !extendedSeeds.isEmpty, "Set WOODCASE_FUZZ_SEEDS to run the extended sweep."),
        arguments: extendedSeeds
    )
    func extended(seed: UInt64) {
        if let failure = Self.failure(seed: seed, collaborative: false) {
            Issue.record(Comment(rawValue: failure))
        }
    }
}
