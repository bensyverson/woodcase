//
//  BatchApplierLockTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A batch line that writes a locked node fails as any refused line does (Ben's ruling of
/// 2026-10-28, leaf `jN9tjN`): the lines around it apply unless the batch is atomic, and
/// an unlock line before it lets it through.
@MainActor
struct BatchApplierLockTests {
    private func apply(_ jsonl: String, atomic: Bool = false, to document: EditableDocument) throws -> BatchReport {
        try BatchApplier.apply(BatchOperation.decodeJSONL(jsonl), to: document, atomic: atomic)
    }

    @Test("Every node verb aimed at a locked node, or inside one, fails its line, naming the unlock", arguments: [
        #"{"op":"set","target":"Board/Card","props":{"common.opacity":0.5}}"#,
        #"{"op":"set","target":"Board/Card/Title","props":{"kind.width":80}}"#,
        #"{"op":"rm","target":"Board/Card"}"#,
        #"{"op":"rm","target":"Board"}"#,
        #"{"op":"mv","target":"Board/Card","parent":"document"}"#,
        #"{"op":"mv","target":"Board/Loose","parent":"Board/Card"}"#,
        #"{"op":"add","parent":"Board/Card","node":{"type":"rectangle","name":"New","width":4,"height":4}}"#,
        #"{"op":"replace","target":"Board/Card","node":{"type":"frame","name":"Card"}}"#,
        #"{"op":"replace","target":"Board","node":{"type":"frame","name":"Board"}}"#,
        #"{"op":"cp","source":"Spare","parent":"Board/Card"}"#,
        ##"{"op":"override","target":"Board/Badge/Dot","props":{"fill":"#FF0000"}}"##,
    ])
    func lockedLineFails(line: String) throws {
        let document = try LockFixture.document()
        let before = document.materialize()
        let report = try apply(line, to: document)
        #expect(report.lines[0].status == .failed, "\(line)")
        #expect(report.lines[0].error?.contains("common.locked") == true, "\(line): \(report.lines[0].error ?? "")")
        #expect(document.materialize() == before)
    }

    @Test("A refused line leaves the batch's other lines applied, as any failed line does")
    func otherLinesApply() throws {
        let document = try LockFixture.document()
        let report = try apply(
            """
            {"op":"set","target":"Board/Loose","props":{"common.opacity":0.5}}
            {"op":"set","target":"Board/Card","props":{"common.opacity":0.5}}
            """,
            to: document
        )
        #expect(report.lines.map(\.status) == [.applied, .failed])
        #expect(document.node(id: "Lse01")?.common.opacity == .literal(0.5))
    }

    @Test("An atomic batch with a refused line writes nothing")
    func atomicWritesNothing() throws {
        let document = try LockFixture.document()
        let before = document.materialize()
        let report = try apply(
            """
            {"op":"set","target":"Board/Loose","props":{"common.opacity":0.5}}
            {"op":"set","target":"Board/Card","props":{"common.opacity":0.5}}
            """,
            atomic: true, to: document
        )
        #expect(report.lines[1].error?.contains("common.locked") == true)
        #expect(document.materialize() == before)
    }

    @Test("An unlock line lets the lines after it write, each logged as its own line")
    func unlockThenWrite() throws {
        let document = try LockFixture.document()
        let refused = try apply(#"{"op":"set","target":"Board/Card","props":{"common.opacity":0.25}}"#, to: document)
        #expect(refused.lines.map(\.status) == [.failed])
        let report = try apply(
            """
            {"op":"set","target":"Board/Card","props":{"common.locked":false}}
            {"op":"set","target":"Board/Card","props":{"common.opacity":0.5}}
            """,
            to: document
        )
        #expect(report.lines.map(\.status) == [.applied, .applied])
        #expect(document.node(id: "Crd01")?.common.opacity == .literal(0.5))
    }

    @Test("A copy of a locked node keeps the lock, and a cp's own assignments still reach inside it")
    func copyOfLockedNode() throws {
        let document = try LockFixture.document()
        let report = try apply(#"{"op":"cp","source":"Board/Card","parent":"document","props":{"Title/kind.width":12}}"#, to: document)
        #expect(report.lines[0].status == .applied, "\(report.lines[0].error ?? "")")
        let copy = try #require(report.lines[0].id)
        #expect(document.node(id: copy)?.isLocked == true)
        let title = try #require(document.childIDs(of: copy).first)
        #expect(try document.node(id: title).map { try NodePropertyCodec.value(at: "kind.width", of: $0) } == 12)
        // Once made, the copy is locked like its source.
        let after = try apply(##"{"op":"set","target":"#\##(copy)","props":{"common.opacity":0.5}}"##, to: document)
        #expect(after.lines[0].error?.contains("common.locked") == true)
    }
}
