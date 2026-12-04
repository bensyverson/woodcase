//
//  PageConvergenceFuzzTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Randomized convergence over documents of several pages: collaborative sessions making
/// page operations, edits, undo and redo, under shuffled and duplicated delivery, with a
/// replica joined by state transfer partway and one replaying the whole log from the seed.
///
/// After every delivery the invariants hold and a whole-document reconciliation changes
/// nothing. `PROBE_SEEDS` is the last seed (30), `PROBE_FROM` the first.
@MainActor
struct PageConvergenceFuzzTests {
    nonisolated struct Config: CustomStringConvertible, Sendable {
        var name: String
        var undoOneIn: Int?
        var peers: Int
        var description: String {
            name
        }
    }

    private nonisolated static let configs = [
        Config(name: "pages2", undoOneIn: nil, peers: 2),
        Config(name: "pages3", undoOneIn: nil, peers: 3),
        Config(name: "pagesUndo", undoOneIn: 4, peers: 3),
    ]

    private static func bytes(_ document: EditableDocument) throws -> String {
        try String(decoding: PenParser.encodeCanonical(document.materialize()), as: UTF8.self)
    }

    /// Where everything stands, for a failure to name.
    private static func places(_ document: EditableDocument) -> [String: String] {
        var places: [String: String] = [:]
        for (index, page) in document.pages.enumerated() {
            places[page.id] = "page \(index) \(page.name ?? "-") \(page.rootIDs)"
        }
        for (id, node) in document.nodes {
            places[id] = "\(document.parents[id] ?? document.rootPages[id] ?? "-") \(document.children[id] ?? []) \(String(describing: node).hashValue)"
        }
        return places
    }

    /// The invariants every replica holds after every delivery.
    private static func broken(_ document: EditableDocument) -> [String] {
        var problems: [String] = []
        if document.pages.isEmpty {
            problems.append("no page")
        }
        var seen: [String: Int] = [:]
        for page in document.pages {
            if document.nodes[page.id] != nil {
                problems.append("\(page.id) is page and node")
            }
            for id in page.rootIDs {
                seen[id, default: 0] += 1
                if document.rootPages[id] != page.id || document.parents[id] != nil {
                    problems.append("\(id) misindexed on \(page.id)")
                }
            }
        }
        for list in document.children.values {
            for id in list {
                seen[id, default: 0] += 1
            }
        }
        for id in document.nodes.keys where seen[id] != 1 {
            problems.append("\(id) listed \(seen[id] ?? 0)x")
        }
        for id in seen.keys where document.nodes[id] == nil {
            problems.append("\(id) listed, not held")
        }
        return problems.sorted()
    }

    private func run(seed: UInt64, config: Config) throws -> [String] {
        var generator = RandomEditGenerator(seed: seed)
        let base = try PageProofFixture.document()
        let rounds = 2 + Int(seed % 4)
        let editsPerRound = 2 + Int(seed % 5)
        let authors = (0 ..< config.peers).map { Author(name: "p\($0)", peerID: PeerID(rawValue: "page_\($0)")) }
        let sessions = authors.map { DocumentSession(document: base, author: $0, file: nil, collaborative: true) }
        var inFlight: [[(operation: CRDTOperation, from: Author)]] = Array(repeating: [], count: sessions.count)
        var log: [CRDTOperation] = []
        var problems: [String] = []
        var joiner: EditableDocument?

        func check(_ document: EditableDocument, _ label: String) throws {
            let invariants = Self.broken(document)
            if !invariants.isEmpty {
                problems.append("\(label): \(invariants.prefix(3))")
            }
            let before = try Self.bytes(document)
            let places = Self.places(document)
            document.reconcileChildrenWithParents()
            if try Self.bytes(document) != before {
                let after = Self.places(document)
                let changed = Set(places.keys).union(after.keys).sorted().filter { places[$0] != after[$0] }
                problems.append("\(label): whole reconcile differs \(changed.prefix(3).map { "\($0) \(places[$0] ?? "-") > \(after[$0] ?? "-")" })")
            }
        }

        func deliver(_ count: Int, to index: Int) throws {
            inFlight[index].shuffle(using: &generator.rng)
            var batch = Array(inFlight[index].prefix(count))
            inFlight[index].removeFirst(min(count, inFlight[index].count))
            batch += batch.filter { _ in Int.random(in: 0 ..< 4, using: &generator.rng) == 0 }
            batch.shuffle(using: &generator.rng)
            while !batch.isEmpty {
                let size = Int.random(in: 1 ... batch.count, using: &generator.rng)
                let chunk = batch.prefix(size)
                batch.removeFirst(chunk.count)
                let change = try sessions[index].submit(.remote(chunk.map(\.operation), from: chunk[chunk.startIndex].from))
                if !change.rejected.isEmpty {
                    problems.append("rejected \(change.rejected.prefix(2))")
                }
                try check(sessions[index].document, "p\(index) remote")
            }
        }

        for round in 0 ..< rounds {
            for (index, session) in sessions.enumerated() {
                for edit in 0 ..< editsPerRound {
                    var origin: SessionOrigin?
                    if let undoOneIn = config.undoOneIn {
                        switch Int.random(in: 0 ..< undoOneIn, using: &generator.rng) {
                        case 0: origin = .undo
                        case 1: origin = .redo
                        default: break
                        }
                    }
                    if origin == nil {
                        origin = generator.pageOperation(for: session.document, label: "p\(index)r\(round)", index: edit)
                            .map { .local(LocalEdit(operations: [$0])) }
                    }
                    // A refused draw (a stranding delete, a taken id) is not an edit.
                    guard let origin else { continue }
                    guard let change = try? session.submit(origin) else {
                        try check(session.document, "p\(index) refused \(origin)")
                        continue
                    }
                    log += change.broadcast
                    for other in sessions.indices where other != index {
                        inFlight[other] += change.broadcast.map { ($0, authors[index]) }
                    }
                    try check(session.document, "p\(index) local")
                }
            }
            for index in sessions.indices where !inFlight[index].isEmpty {
                try deliver(Int.random(in: 0 ... inFlight[index].count, using: &generator.rng), to: index)
            }
            if round == rounds / 2, let transfer = sessions[0].document.stateTransfer() {
                let data = try JSONEncoder().encode(transfer)
                joiner = try EditableDocument(
                    joining: JSONDecoder().decode(CRDTStateTransfer.self, from: data),
                    peerID: PeerID(rawValue: "page_join")
                )
            }
        }
        for index in sessions.indices {
            try deliver(inFlight[index].count, to: index)
        }

        let first = try Self.bytes(sessions[0].document)
        for (index, session) in sessions.enumerated() {
            if session.document.crdtDocument?.heldOperations.isEmpty != true {
                problems.append("peer \(index) holds ops")
            }
            if try Self.bytes(session.document) != first {
                problems.append("diverged 0/\(index)")
            }
        }
        let replayer = EditableDocument(from: base, peerID: PeerID(rawValue: "page_replay"))
        var shuffled = log
        shuffled.shuffle(using: &generator.rng)
        replayer.applyRemote(shuffled)
        if try Self.bytes(replayer) != first {
            problems.append("replay differs")
        }
        if let joiner {
            var late = log
            late.shuffle(using: &generator.rng)
            joiner.applyRemote(late)
            if try Self.bytes(joiner) != first {
                problems.append("joiner differs")
            }
        }
        return problems
    }

    @Test("Replicas of a document of several pages converge", arguments: configs)
    func randomized(config: Config) throws {
        let last = UInt64(ProcessInfo.processInfo.environment["PROBE_SEEDS"] ?? "") ?? 30
        let first = UInt64(ProcessInfo.processInfo.environment["PROBE_FROM"] ?? "") ?? 1
        var failures: [String] = []
        for seed in first ... last {
            let problems = try run(seed: seed, config: config)
            if !problems.isEmpty {
                failures.append("seed \(seed): \(problems.prefix(3).joined(separator: " || ").prefix(600))")
            }
        }
        for failure in failures.prefix(6) {
            print("PAGES \(config.name) \(failure)")
        }
        #expect(failures.isEmpty, "\(failures.count) seeds failed")
    }
}
