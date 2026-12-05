//
//  DocumentRevisionBatchTokenTests.swift
//  WoodcaseCommandTests
//

import ArgumentParser
import Foundation
import Testing
import Woodcase
@testable import WoodcaseCommandCore

/// A document revision quoted where a node's belongs, on a `woodcase apply` line.
@Suite("Document revision tokens in apply")
struct DocumentRevisionBatchTokenTests {
    private func revisions(_ fixture: CommandFixture, node id: String) throws -> (document: String, node: String) {
        let run = try fixture.run("tree", fixture.file.path, "--json")
        let report = try JSONDecoder().decode(TreeReport.self, from: Data(run.stdout.utf8))
        let row = try #require(report.rows.first { $0.id == id }, "no row for \(id)")
        return (report.revision, row.rev)
    }

    @Test(
        "A later batch line quoting the pre-batch document revision fares as its node rev would"
    )
    func laterLineQuotingTheBatchStartRevision() throws {
        let fixture = try CommandFixture(fixture: "batch.pen")
        let revs = try revisions(fixture, node: "Ttl01")
        let ops = Data("""
        {"op":"set","target":"Canvas/Cards/First","props":{"kind.width":170}}
        {"op":"set","target":"Canvas/Title","props":{"kind.content":"Hi"},"rev":"\(revs.document)"}
        """.utf8)

        let run = try fixture.run(["apply", fixture.file.path, "-F", "-"], stdin: ops)

        #expect(run.status == 0, "\(run.stdout)")
    }

    @Test(
        "A stale document revision on an apply line says what the token was"
    )
    func staleDocumentRevisionOnAnApplyLine() throws {
        let fixture = try CommandFixture(fixture: "batch.pen")
        let token = try revisions(fixture, node: "Ttl01").document
        _ = try fixture.run("set", fixture.file.path, "Canvas/Cards/First", "kind.width=170", "--as", "ana")
        let ops = Data(#"{"op":"set","target":"Canvas/Title","props":{"kind.content":"Hi"},"rev":"\#(token)"}"#.utf8)

        let run = try fixture.run(["apply", fixture.file.path, "-F", "-"], stdin: ops)

        #expect(run.status == ExitCode.conflict.rawValue)
        #expect((run.stdout + run.stderr).contains("\(token) is the document's revision"))
    }

    @Test(
        "apply --retry says no hint for a line it did not re-run"
    )
    func retryDoesNotRepeatHints() throws {
        let fixture = try CommandFixture(fixture: "batch.pen")
        let token = try revisions(fixture, node: "Ttl01").document
        let opsURL = fixture.root.appendingPathComponent("ops.jsonl")
        try Data("""
        {"op":"set","target":"Canvas/Title","props":{"kind.content":"Hi"},"rev":"\(token)"}
        {"op":"set","target":"Canvas/Nope","props":{"kind.content":"Hi"}}
        """.utf8).write(to: opsURL)
        let first = try fixture.run("apply", fixture.file.path, "-F", opsURL.path, "--json")
        let reportURL = fixture.root.appendingPathComponent("report.json")
        try Data(first.stdout.utf8).write(to: reportURL)

        let retry = try fixture.run("apply", fixture.file.path, "-F", opsURL.path, "--retry", reportURL.path)

        #expect(!retry.stderr.contains("document's revision"))
    }

    @Test("A genuinely stale node rev on an apply line gets the plain conflict, with no document-revision note")
    func staleNodeRevGetsNoNote() throws {
        let fixture = try CommandFixture(fixture: "batch.pen")
        let nodeRev = try revisions(fixture, node: "Ttl01").node
        _ = try fixture.run("set", fixture.file.path, "Canvas/Title", "kind.content=Foreign", "--as", "ana")
        let ops = Data(#"{"op":"set","target":"Canvas/Title","props":{"kind.content":"Hi"},"rev":"\#(nodeRev)"}"#.utf8)

        let run = try fixture.run(["apply", fixture.file.path, "-F", "-"], stdin: ops)

        #expect(run.status == ExitCode.conflict.rawValue)
        #expect(run.stdout.contains("has changed: rev was \(nodeRev)"))
        #expect(!(run.stdout + run.stderr).contains("is the document's revision"))
    }

    @Test("A document-wide rev quoting a pre-batch revision after a foreign write refuses, and the batch's start revision passes")
    func documentWideRevFailsClosed() throws {
        let fixture = try CommandFixture(fixture: "batch.pen")
        let token = try revisions(fixture, node: "Ttl01").document
        let current = Data("""
        {"op":"set","target":"Canvas/Cards/First","props":{"kind.width":170}}
        {"op":"pageAdd","name":"Extras","rev":"\(token)"}
        """.utf8)
        let passes = try fixture.run(["apply", fixture.file.path, "-F", "-"], stdin: current)
        #expect(passes.status == 0, "\(passes.stdout)")

        let stale = try revisions(fixture, node: "Ttl01").document
        _ = try fixture.run("set", fixture.file.path, "Canvas/Title", "kind.content=Foreign", "--as", "ana")
        let refused = try fixture.run(
            ["apply", fixture.file.path, "-F", "-"],
            stdin: Data("""
            {"op":"set","target":"Canvas/Cards/First","props":{"kind.width":180}}
            {"op":"pageAdd","name":"Second","rev":"\(stale)"}
            """.utf8)
        )

        #expect(refused.status == ExitCode.conflict.rawValue, "\(refused.stdout)")
        let pages = try fixture.run("pages", fixture.file.path)
        #expect(!pages.stdout.contains("Second"))
    }

    @Test("A foreign write to the line's own node before the batch still refuses the old document revision")
    func foreignWriteToTheSameNodeStillRefuses() throws {
        let fixture = try CommandFixture(fixture: "batch.pen")
        let token = try revisions(fixture, node: "Ttl01").document
        _ = try fixture.run("set", fixture.file.path, "Canvas/Title", "kind.content=Foreign", "--as", "ana")
        let ops = Data("""
        {"op":"set","target":"Canvas/Cards/First","props":{"kind.width":170}}
        {"op":"set","target":"Canvas/Title","props":{"kind.content":"Hi"},"rev":"\(token)"}
        """.utf8)

        let run = try fixture.run(["apply", fixture.file.path, "-F", "-"], stdin: ops)

        #expect(run.status == ExitCode.conflict.rawValue)
        let title = try fixture.run("get", fixture.file.path, "Canvas/Title")
        #expect(title.stdout.contains("Foreign"))
    }
}
