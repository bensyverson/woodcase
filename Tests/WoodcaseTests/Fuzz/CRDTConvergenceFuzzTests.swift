//
//  CRDTConvergenceFuzzTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Randomized convergence: three collaborative sessions, shuffled and duplicated
/// delivery, and a replica that replays the whole broadcast log from the seed. The
/// `replaceAndJoin` configurations add replacements and a replica joined mid-run.
///
/// `PROBE_SEEDS` is the last seed (30), `PROBE_FROM` the first, `PROBE_CONFIG` one
/// configuration by name.
@MainActor
struct CRDTConvergenceFuzzTests {
    private struct Delivery {
        var operation: CRDTOperation
        var from: Author
    }

    nonisolated struct Config: CustomStringConvertible, Sendable {
        var name: String
        var merge: Bool
        var undoOneIn: Int?
        var peers: Int
        /// Whether peers also replace subtrees under their own ids, and a replica joins
        /// from the first peer's state transfer partway through.
        var replaceAndJoin = false
        var description: String {
            name
        }
    }

    private static func bytes(_ document: EditableDocument) -> String {
        (try? String(data: PenParser.encodeForFile(document.materialize()), encoding: .utf8) ?? "?") ?? "?"
    }

    /// A node listed twice, or held but listed nowhere.
    private static func integrity(_ document: EditableDocument) -> [String] {
        var seen: [String: Int] = [:]
        for id in document.rootIDs(onPage: document.firstPageID) {
            seen[id, default: 0] += 1
        }
        for list in document.children.values {
            for id in list {
                seen[id, default: 0] += 1
            }
        }
        var problems: [String] = []
        for id in document.nodes.keys where seen[id] != 1 {
            problems.append("\(id) listed \(seen[id] ?? 0)x parent \(document.parents[id] ?? "root")")
        }
        for id in seen.keys where document.nodes[id] == nil {
            problems.append("\(id) listed, not held")
        }
        return problems.sorted()
    }

    private static func difference(_ a: EditableDocument, _ b: EditableDocument) -> String? {
        var lines: [String] = []
        let ids = Set(a.nodes.keys).union(b.nodes.keys).sorted()
        for id in ids {
            if a.nodes[id] == nil || b.nodes[id] == nil {
                lines.append("\(id) present \(a.nodes[id] != nil)/\(b.nodes[id] != nil)")
                continue
            }
            if a.parents[id] != b.parents[id] {
                lines.append("\(id) parent \(a.parents[id] ?? "root")/\(b.parents[id] ?? "root")")
            }
            if a.children[id] != b.children[id] {
                lines.append("\(id) children \(String(describing: a.children[id]))/\(String(describing: b.children[id]))")
            }
            if a.nodes[id] != b.nodes[id] {
                let encoder = JSONEncoder()
                encoder.outputFormatting = .sortedKeys
                let one = (try? String(data: encoder.encode(a.nodes[id]!), encoding: .utf8)) ?? "?"
                let two = (try? String(data: encoder.encode(b.nodes[id]!), encoding: .utf8)) ?? "?"
                // A replica joined from encoded state holds a whole number in an
                // override as an integer, so nodes compare as they encode.
                if one != two {
                    lines.append("\(id) node differs: \(one) / \(two)")
                }
            }
        }
        if a.rootIDs(onPage: a.firstPageID) != b.rootIDs(onPage: b.firstPageID) {
            lines.append("roots \(a.rootIDs(onPage: a.firstPageID)) / \(b.rootIDs(onPage: b.firstPageID))")
        }
        if lines.isEmpty, bytes(a) != bytes(b) {
            lines.append("bytes differ")
        }
        return lines.isEmpty ? nil : lines.prefix(4).joined(separator: "; ")
    }

    private func run(seed: UInt64, config: Config, rounds: Int, editsPerRound: Int) throws -> [String] {
        var generator = RandomEditGenerator(seed: seed)
        let base = FuzzFixture.document()
        let authors = (0 ..< config.peers).map { Author(name: "p\($0)", peerID: PeerID(rawValue: "probe_\($0)")) }
        let sessions = authors.map { DocumentSession(document: base, author: $0, file: nil, collaborative: true) }
        var inFlight: [[Delivery]] = Array(repeating: [], count: sessions.count)
        var log: [CRDTOperation] = []
        var problems: [String] = []
        var joiner: EditableDocument?

        func deliver(_ count: Int, to index: Int) throws {
            inFlight[index].shuffle(using: &generator.rng)
            var batch = Array(inFlight[index].prefix(count))
            inFlight[index].removeFirst(min(count, inFlight[index].count))
            batch += batch.filter { _ in Int.random(in: 0 ..< 4, using: &generator.rng) == 0 }
            batch.shuffle(using: &generator.rng)
            while !batch.isEmpty {
                let size = Int.random(in: 1 ... max(1, batch.count), using: &generator.rng)
                let chunk = batch.prefix(size)
                batch.removeFirst(chunk.count)
                let change = try sessions[index].submit(.remote(chunk.map(\.operation), from: chunk[chunk.startIndex].from))
                if !change.rejected.isEmpty {
                    problems.append("rejected \(change.rejected.prefix(2))")
                }
            }
        }

        for round in 0 ..< rounds {
            for (index, session) in sessions.enumerated() {
                let label = "p\(index)r\(round)"
                for edit in 0 ..< editsPerRound {
                    var origin: SessionOrigin?
                    if let undoOneIn = config.undoOneIn {
                        switch Int.random(in: 0 ..< undoOneIn, using: &generator.rng) {
                        case 0: origin = .undo
                        case 1: origin = .redo
                        default: break
                        }
                    }
                    if origin == nil, config.replaceAndJoin, Int.random(in: 0 ..< 5, using: &generator.rng) == 0 {
                        origin = Self.replacement(in: session.document, rng: &generator.rng)
                            .map { .local(LocalEdit(operations: [$0])) }
                    }
                    if origin == nil {
                        let operation = config.merge
                            ? generator.mergeOperation(for: session.document, label: label, index: edit)
                            : generator.operation(for: session.document, label: label, index: edit)
                        origin = operation.map { .local(LocalEdit(operations: [$0])) }
                    }
                    guard let origin, let change = try? session.submit(origin) else { continue }
                    log += change.broadcast
                    for other in sessions.indices where other != index {
                        inFlight[other] += change.broadcast.map { Delivery(operation: $0, from: authors[index]) }
                    }
                }
            }
            for index in sessions.indices where !inFlight[index].isEmpty {
                try deliver(Int.random(in: 0 ... inFlight[index].count, using: &generator.rng), to: index)
            }
            if config.replaceAndJoin, round == rounds / 2, let transfer = sessions[0].document.stateTransfer() {
                let data = try JSONEncoder().encode(transfer)
                joiner = try EditableDocument(
                    joining: JSONDecoder().decode(CRDTStateTransfer.self, from: data),
                    peerID: PeerID(rawValue: "probe_join")
                )
            }
        }
        for index in sessions.indices {
            try deliver(inFlight[index].count, to: index)
        }

        for (index, session) in sessions.enumerated() {
            if session.document.crdtDocument?.heldOperations.isEmpty != true {
                problems.append("peer \(index) holds ops")
            }
            let broken = Self.integrity(session.document)
            if !broken.isEmpty {
                problems.append("peer \(index) integrity \(broken.prefix(3))")
            }
            if index > 0, let diff = Self.difference(sessions[0].document, session.document) {
                problems.append("diverged 0/\(index): \(diff)")
            }
        }
        let replayer = EditableDocument(from: base, peerID: PeerID(rawValue: "probe_replay"))
        var shuffled = log
        shuffled.shuffle(using: &generator.rng)
        replayer.applyRemote(shuffled)
        if let diff = Self.difference(sessions[0].document, replayer) {
            problems.append("replay differs: \(diff)")
        }
        if let joiner {
            var late = log
            late.shuffle(using: &generator.rng)
            joiner.applyRemote(late)
            if let diff = Self.difference(sessions[0].document, joiner) {
                problems.append("joiner differs: \(diff)")
            }
        }
        return problems
    }

    /// A replacement of a random node under its own id: as a frame keeping some of its
    /// children in another order, a group keeping them all, or a rectangle.
    private static func replacement(in document: EditableDocument, rng: inout SeededRandomNumberGenerator) -> EditOperation? {
        guard let id = document.nodes.keys.sorted().randomElement(using: &rng),
              let subtree = try? document.materializeSubtree(rootID: id)
        else { return nil }
        let children = subtree.kind.inlineChildrenIfPresent ?? []
        let kind: PenNode.Kind = switch Int.random(in: 0 ..< 3, using: &rng) {
        case 0: .frame(PenNode.FrameData(children: Array(children.shuffled(using: &rng).dropLast(Int.random(in: 0 ... 1, using: &rng)))))
        case 1: .group(PenNode.GroupData(children: children))
        default: .rectangle(PenNode.RectangleData(width: .fixed(Double(Int.random(in: 1 ... 50, using: &rng)))))
        }
        return .replaceSubtree(.init(node: PenNode(id: id, common: subtree.common, kind: kind)))
    }

    private nonisolated static let configs = [
        Config(name: "crdt3", merge: false, undoOneIn: nil, peers: 3),
        Config(name: "merge3", merge: true, undoOneIn: nil, peers: 3),
        Config(name: "crdtUndo", merge: false, undoOneIn: 6, peers: 3),
        Config(name: "mergeUndo", merge: true, undoOneIn: 6, peers: 3),
        Config(name: "replaceJoin", merge: true, undoOneIn: nil, peers: 3, replaceAndJoin: true),
        Config(name: "replaceJoinUndo", merge: true, undoOneIn: 5, peers: 3, replaceAndJoin: true),
    ]

    @Test("Randomized replicas converge", arguments: configs)
    func randomized(config: Config) throws {
        let count = UInt64(ProcessInfo.processInfo.environment["PROBE_SEEDS"] ?? "") ?? 30
        if let only = ProcessInfo.processInfo.environment["PROBE_CONFIG"], only != config.name {
            return
        }
        var failures: [String] = []
        let first = UInt64(ProcessInfo.processInfo.environment["PROBE_FROM"] ?? "") ?? 1
        for seed in first ... count {
            let rounds = 2 + Int(seed % 5)
            let problems = try run(seed: seed, config: config, rounds: rounds, editsPerRound: 3 + Int(seed % 7))
            if !problems.isEmpty {
                failures.append("seed \(seed) r\(rounds): \(problems.prefix(2).joined(separator: " || ").prefix(700))")
            }
        }
        if !failures.isEmpty {
            print("PROBE \(config.name) failures \(failures.count) up to seed \(count)")
        }
        for failure in failures.prefix(5) {
            print("PROBE \(config.name) \(failure)")
        }
        #expect(failures.isEmpty)
    }
}
