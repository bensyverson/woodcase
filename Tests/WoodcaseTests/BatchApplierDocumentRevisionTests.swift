//
//  BatchApplierDocumentRevisionTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A batch line's `rev` or bare `guard` quoting the document's current revision is let
/// through with a ``RevisionHint``; a stale one is the conflict it always was.
@MainActor
struct BatchApplierDocumentRevisionTests {
    private func apply(_ jsonl: String, to document: EditableDocument) throws -> BatchReport {
        try BatchApplier.apply(BatchOperation.decodeJSONL(jsonl), to: document)
    }

    @Test("A line whose rev is the current document revision applies and carries a hint")
    func revLineApplies() throws {
        let document = try LockFixture.document()
        let token = document.documentRevision
        let report = try apply(
            #"{"op":"set","target":"Board/Loose","props":{"common.opacity":0.5},"rev":"\#(token)"}"#,
            to: document
        )
        #expect(report.lines[0].status == .applied)
        #expect(report.lines[0].revisionHints == [RevisionHint(option: .rev, token: token)])
        #expect(document.node(id: "Lse01")?.common.opacity == .literal(0.5))
    }

    @Test("A stale document revision on a line is still a revision conflict")
    func staleRevLineFails() throws {
        let document = try LockFixture.document()
        let token = document.documentRevision
        _ = try apply(#"{"op":"set","target":"Board/Loose","props":{"common.opacity":0.4}}"#, to: document)
        let report = try apply(
            #"{"op":"set","target":"Board/Loose","props":{"common.opacity":0.5},"rev":"\#(token)"}"#,
            to: document
        )
        #expect(report.lines[0].status == .failed)
        #expect(report.lines[0].isRevisionConflict)
        #expect(report.lines[0].revisionHints.isEmpty)
    }

    @Test("A bare guard on the current document revision passes with a hint; a node's own rev does not")
    func bareGuardPasses() throws {
        let document = try LockFixture.document()
        let pinned = try BatchOperation.decodeJSONL(
            #"{"op":"set","target":"Board/Loose","props":{"common.opacity":0.5},"guard":"\#(document.documentRevision)"}"#
        )
        let hints = try BatchApplier.checkGuards(pinned, in: document)
        #expect(hints == [RevisionHint(option: .pin, token: document.documentRevision)])

        let own = try BatchOperation.decodeJSONL(
            #"{"op":"set","target":"Board/Loose","props":{"common.opacity":0.5},"guard":"\#(#require(document.revision(of: "Lse01")))"}"#
        )
        #expect(try BatchApplier.checkGuards(own, in: document).isEmpty)
    }

    @Test("The hint names the option, the token and the commands that print a node's rev")
    func hintMessage() {
        let message = RevisionHint(option: .pin, token: "0123456789abcdef").message(file: "a.pen")
        #expect(message.contains("--guard 0123456789abcdef is the document's revision"))
        #expect(message.contains("woodcase get a.pen"))
        #expect(message.contains("woodcase tree a.pen --json"))
    }
}
