//
//  PageUndoFuzzTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Random runs of page and node operations over the three-page proof fixture, then
/// everything undone: by a session's history and by `woodcase undo`'s walk of the
/// activity log. Either way the original bytes come back.
@MainActor
struct PageUndoFuzzTests {
    nonisolated static let seeds: [UInt64] = [1, 7, 42, 404, 1234, 2718, 9999, 31337, 65537, 123_456]

    private static let steps = 80

    /// What a run must exercise to mean anything.
    private static func feature(_ operation: EditOperation, in document: EditableDocument) -> String? {
        switch operation {
        case .insertPage: return "insert page"
        case let .deletePage(delete):
            return document.strandedInstances(deletingPage: delete.pageID).isEmpty ? "delete page" : "detaching page delete"
        case .movePage: return "move page"
        case .updatePage: return "update page"
        case let .moveNode(move):
            guard move.newParentID == nil, let page = move.pageID, page != document.pageID(containing: move.nodeID)
            else { return nil }
            return "move across pages"
        default: return nil
        }
    }

    private static let required: Set<String> = [
        "insert page", "delete page", "detaching page delete", "move page", "update page", "move across pages",
    ]

    /// Whether an operation puts a node into a container written without a `children`
    /// key. Undoing it leaves `"children": []` behind, on one page or several: the open
    /// defect ``PageUndoDeclarationProbeTests`` states. The runs leave such operations
    /// out.
    private static func fillsUndeclaredList(_ operation: EditOperation, in document: EditableDocument) -> Bool {
        let parent: String? = switch operation {
        case let .insertNode(insert): insert.parentID
        case let .moveNode(move): move.newParentID
        default: nil
        }
        return parent.map { document.nodes[$0] != nil && document.children[$0] == nil } ?? false
    }

    /// One seed's next operation, unless it is one the runs leave out.
    private static func draw(
        _ generator: inout RandomEditGenerator, for document: EditableDocument, label: String, index: Int
    ) -> EditOperation? {
        generator.pageOperation(for: document, label: label, index: index)
            .flatMap { fillsUndeclaredList($0, in: document) ? nil : $0 }
    }

    @Test("The seeds between them exercise every page operation")
    func seedsCoverPageWork() throws {
        var seen: Set<String> = []
        for seed in Self.seeds {
            var generator = RandomEditGenerator(seed: seed)
            let document = try EditableDocument(from: PageProofFixture.document())
            for index in 0 ..< Self.steps {
                guard let operation = Self.draw(&generator, for: document, label: "C", index: index) else { continue }
                let feature = Self.feature(operation, in: document)
                if (try? document.apply(operation)) != nil, let feature {
                    seen.insert(feature)
                }
            }
        }
        #expect(seen.isSuperset(of: Self.required), "only \(seen.sorted())")
    }

    /// Every page's revision, and the document's, against a document built from scratch:
    /// the memo an edit must forget.
    private static func revisionsAgree(_ document: EditableDocument) -> Bool {
        let scratch = EditableDocument(from: document.materialize())
        return document.pages.allSatisfy { document.revision(of: $0.id) == scratch.revision(of: $0.id) }
            && document.documentRevision == scratch.documentRevision
    }

    @Test("Session history undoes a random run to the original bytes, and redoes it", arguments: seeds)
    func sessionUndoAll(seed: UInt64) throws {
        var generator = RandomEditGenerator(seed: seed)
        let session = try DocumentSession(
            document: PageProofFixture.document(), author: Author(name: "ana", peerID: PeerID(rawValue: "ana"))
        )
        let document = session.document
        let original = try PageProofFixture.bytes(document)
        for index in 0 ..< Self.steps {
            guard let operation = Self.draw(&generator, for: document, label: "S", index: index) else { continue }
            let group: UndoGroup = Int.random(in: 0 ..< 4, using: &generator.rng) == 0 ? .coalesce("g\(index / 8)") : .new
            let before = document.materialize()
            do {
                try session.submit(.local(LocalEdit(operations: [operation], undoGroup: group)))
            } catch {
                #expect(document.materialize() == before, "seed \(seed) step \(index): a refused \(operation) changed the document")
            }
            #expect(Self.revisionsAgree(document), "seed \(seed) step \(index): a stale revision after \(operation)")
        }
        let edited = try PageProofFixture.bytes(document)

        func unwind(_ direction: SessionOrigin, while more: () -> Bool) throws {
            while more() {
                let change = try session.submit(direction)
                #expect(change.kept.isEmpty && change.unrestored.isEmpty, "seed \(seed): \(change.kept) \(change.unrestored)")
            }
        }
        try unwind(.undo) { session.canUndo }
        #expect(try PageProofFixture.bytes(document) == original, "seed \(seed): undo-all")
        #expect(Self.revisionsAgree(document), "seed \(seed): a stale revision after undo-all")
        try unwind(.redo) { session.canRedo }
        #expect(try PageProofFixture.bytes(document) == edited, "seed \(seed): redo-all")
        try unwind(.undo) { session.canUndo }
        #expect(try PageProofFixture.bytes(document) == original, "seed \(seed): undo-all again")
    }

    @Test("The activity log undoes a random run to the original bytes", arguments: seeds)
    func logUndoAll(seed: UInt64) async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("PageUndoFuzz-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("pages.pen")
        try Data().write(to: url)
        let log = ActivityLog(home: directory.appendingPathComponent("home"))

        var generator = RandomEditGenerator(seed: seed)
        let document = try EditableDocument(from: PageProofFixture.document())
        let original = try PageProofFixture.bytes(document)
        var rows: [ActivityEvent] = []
        for index in 0 ..< Self.steps {
            guard let operation = Self.draw(&generator, for: document, label: "L", index: index) else { continue }
            let recorder = ActivityRecorder(document: document, file: url, identity: "ana", batch: "b\(index)")
            guard (try? recorder.apply(operation)) != nil else { continue }
            rows += recorder.events
        }
        try await log.append(rows)
        #expect(try PageProofFixture.bytes(document) != original)

        let recorder = ActivityRecorder(document: document, file: url, identity: "ana", batch: "undo")
        let result = try ActivityUndo.reverse(
            in: document, through: recorder, editing: url, log: log, identity: "ana", limit: .max
        )

        #expect(result.stopped == nil, "seed \(seed): \(String(describing: result.stopped))")
        #expect(result.undone.count == rows.count, "seed \(seed)")
        #expect(try PageProofFixture.bytes(document) == original, "seed \(seed): undo-all by log")
    }
}
