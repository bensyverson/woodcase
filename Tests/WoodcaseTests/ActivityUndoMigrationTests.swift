//
//  ActivityUndoMigrationTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// ``ActivityUndo`` says when the external row that stops it sits under a `migrate`.
struct ActivityUndoMigrationTests {
    /// Walks a log of `ops`, oldest first, none of whose revisions the document holds
    /// but the migrate's and the external's.
    private func walk(_ ops: [ActivityEvent.Kind]) async throws -> ActivityUndo.Result {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("ActivityUndoMigration-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("old.pen")
        try Data().write(to: url)
        let log = ActivityLog(home: directory.appendingPathComponent("home"))
        let document = EditableDocument(from: PenDocument(children: []))
        let rows = ops.enumerated().map { index, op in
            ActivityEvent(
                time: Date(timeIntervalSince1970: 1_788_000_000 + Double(index)), identity: "ana", file: url, op: op,
                revision: op == .set ? "00000000" : document.documentRevision, batch: "b\(index)"
            )
        }
        try await log.append(rows)
        let recorder = ActivityRecorder(document: document, file: url, identity: "ana", batch: "u")
        return try ActivityUndo.reverse(in: document, through: recorder, editing: url, log: log, identity: "ana")
    }

    @Test("An external row directly under a migrate comes with that migrate row")
    func underAMigrate() async throws {
        let result = try await walk([.set, .external, .migrate, .migrate])
        #expect(result.stopped != nil)
        #expect(result.migration?.op == .migrate)
        #expect(result.migration?.batch == "b2")
    }

    @Test("An external row under anything else comes with none", arguments: [[ActivityEvent.Kind.set, .external], [.migrate, .external], [.migrate, .external, .undo]])
    func elsewhere(ops: [ActivityEvent.Kind]) async throws {
        let result = try await walk(ops)
        #expect(result.stopped != nil)
        #expect(result.migration == nil)
    }
}
