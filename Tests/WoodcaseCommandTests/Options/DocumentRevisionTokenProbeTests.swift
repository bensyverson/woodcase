//
//  DocumentRevisionTokenProbeTests.swift
//  WoodcaseCommandTests
//

import ArgumentParser
import Foundation
import Testing
import Woodcase
@testable import WoodcaseCommandCore

/// Red probes from the review of Q1Sj2e (510d831), for findings filed rather than fixed.
///
/// Each is disabled until its fix lands; enable it as that fix's red test.
@Suite("Q1Sj2e review probes")
struct DocumentRevisionTokenProbeTests {
    private func revisions(_ fixture: CommandFixture, node id: String) throws -> (document: String, node: String) {
        let run = try fixture.run("tree", fixture.file.path, "--json")
        let report = try JSONDecoder().decode(TreeReport.self, from: Data(run.stdout.utf8))
        let row = try #require(report.rows.first { $0.id == id }, "no row for \(id)")
        return (report.revision, row.rev)
    }

    @Test(
        "A later batch line quoting the pre-batch document revision fares as its node rev would",
        .disabled("FfRvHe: refused once an earlier line of the batch wrote elsewhere")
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
        "A stale document revision on an apply line says what the token was",
        .disabled("FfRvHe: the batch report says the node changed, with no StaleDocumentRevisionNote")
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
        "apply --retry says no hint for a line it did not re-run",
        .disabled("oH0KNF: the previous report's hints are said again")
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
}
