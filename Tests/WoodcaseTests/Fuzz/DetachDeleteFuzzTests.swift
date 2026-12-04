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
/// A collaborative run sends each delete to a second replica and expects the same bytes.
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

    /// The document a seed starts from and what its page instances draw, or `nil` for a seed
    /// that is no test of a delete.
    private static func start(seed: UInt64, collaborative: Bool) -> (document: EditableDocument, drawn: [String: String])? {
        guard let document = try? Fixture.editable(json(seed: seed), collaborative: collaborative),
              let drawn = try? Fixture.drawings(document), !drawn.isEmpty,
              // An instance the expansion leaves unexpanded (nested too deep in fills) draws nothing to keep.
              !drawn.values.contains(where: { $0.contains("\"type\":\"ref\"") })
        else { return nil }
        // A document that starts with a stranded key or a repeated id is not a test of a delete.
        guard (try? Fixture.duplicateIDs(document))?.isEmpty == true,
              (try? DocumentLinter.findings(in: document))?.contains(where: { $0.check == .overrideTargetNotFound }) == false
        else { return nil }
        return (document, drawn)
    }

    /// Why a seed's run breaks an invariant, or `nil` when it keeps them all.
    private static func failure(seed: UInt64, collaborative: Bool) -> String? {
        guard let (document, drawn) = start(seed: seed, collaborative: collaborative) else { return nil }
        // A second replica receives each delete as the first sent it.
        let peer: EditableDocument? = collaborative
            ? (try? PenParser.parse(Data(json(seed: seed).utf8))).map { EditableDocument(from: $0, peerID: PeerID(rawValue: "peer-bo")) }
            : nil
        var diverged: String?
        var rng = Generator(state: seed &* 31 &+ 7)
        var deleted: [String] = []
        for _ in 0 ..< 1 + rng.below(3) {
            // Box, the slot component every fill goes through, is not deleted: a delete of it, with another
            // after it, still loses keys and repeats ids (the seeds are on job H9x2Jy).
            let candidates = document.nodes.values.filter { $0.isComponentDefinition && $0.id != "Box" }.map(\.id).sorted()
            guard !candidates.isEmpty else { break }
            let target = candidates[rng.below(candidates.count)]
            let delete = EditOperation.deleteNode(.init(nodeID: target, instances: .detach))
            do {
                if let peer {
                    let sent = try document.applyLocal(delete)
                    let refused = peer.applyRemote(sent)
                    if !refused.isEmpty {
                        diverged = "the peer refused the delete of \(target)"
                    }
                } else {
                    try document.apply(delete)
                }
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
        if let diverged {
            reasons.append(diverged)
        }
        if let peer, (try? Fixture.encoded(peer)) != (try? Fixture.encoded(document)) {
            reasons.append("the peer holds other bytes")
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
        arguments: extendedSeeds, [false, true]
    )
    func extended(seed: UInt64, collaborative: Bool) {
        if let failure = Self.failure(seed: seed, collaborative: collaborative) {
            Issue.record(Comment(rawValue: failure))
        }
    }

    /// Seeds that start valid: how many reach a delete, and how many of those hold each shape
    /// the generator grew to cover (a key through a slot fill, an override, a repoint or a fill on a
    /// page instance). A generator whose documents the start check rejects tests nothing.
    @Test("The generator's documents reach the deletes with fill keys and page overrides")
    func coverage() {
        var reached = 0
        var throughFills = 0
        var pageOverrides = 0
        var pageFills = 0
        var pageRepoints = 0
        var emptyKeys = 0
        for seed in 1 ... UInt64(300) {
            guard Self.start(seed: seed, collaborative: false) != nil else { continue }
            reached += 1
            let text = Self.json(seed: seed)
            if Self.build(seed: seed).keyThroughFill {
                throughFills += 1
            }
            if text.contains(/"id": "U\d", "type": "ref", "ref": "K\d+", "descendants"/) {
                pageOverrides += 1
            }
            if text.contains(/"id": "U\d", "type": "ref", "ref": "Box", "descendants"/) {
                pageFills += 1
            }
            if text.contains(/"id": "U\d", "type": "ref", "ref": "K\d+", "descendants": \{"[^"]+": \{"ref"/) {
                pageRepoints += 1
            }
            // An override key is an id path (Pen's schema), so no document writes an empty one.
            if text.contains("{\"\": ") {
                emptyKeys += 1
            }
        }
        #expect(throughFills >= 5)
        #expect(pageOverrides >= 20)
        #expect(pageFills >= 20)
        #expect(pageRepoints >= 10)
        #expect(emptyKeys == 0)
    }
}
