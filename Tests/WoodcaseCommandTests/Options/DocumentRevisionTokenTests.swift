//
//  DocumentRevisionTokenTests.swift
//  WoodcaseCommandTests
//

import ArgumentParser
import Foundation
import Testing
import Woodcase
@testable import WoodcaseCommandCore

/// A write that quotes the *document's* revision where a node's belongs.
///
/// The house rule it pins: refuse when the result would be wrong, hint when it is right
/// but suboptimal. A current document revision is strictly stronger than a node match, so
/// the write proceeds and says what to quote instead; a stale one refuses, and names the
/// token for what it was.
@Suite("A document revision quoted as --rev or --guard")
struct DocumentRevisionTokenTests {
    // MARK: - Helpers

    /// The document revision and one node's revision, as `tree --json` reports them.
    private func revisions(_ fixture: CommandFixture, node id: String) throws -> (document: String, node: String) {
        let run = try fixture.run("tree", fixture.file.path, "--json")
        let report = try JSONDecoder().decode(TreeReport.self, from: Data(run.stdout.utf8))
        let row = try #require(report.rows.first { $0.id == id }, "no row for \(id)")
        return (report.revision, row.rev)
    }

    private func title(_ fixture: CommandFixture) throws -> String? {
        try PenFileProbe(fixture.file).node("Canvas/Title")?.textContent
    }

    // MARK: - Current: accepted, with a hint

    @Test("--rev given the current document revision writes, exits 0, and hints on stderr")
    func currentDocumentRevisionOnRev() throws {
        let fixture = try CommandFixture(fixture: "batch.pen")
        let token = try revisions(fixture, node: "Ttl01").document

        let run = try fixture.run(
            "set", fixture.file.path, "Canvas/Title", "kind.content=Hello", "--rev", token
        )

        #expect(run.status == 0)
        #expect(try title(fixture) == "Hello")
        #expect(run.stderr.contains("--rev \(token) is the document's revision"))
        #expect(run.stderr.contains("any foreign write anywhere"))
        #expect(run.stderr.contains("woodcase get"))
    }

    @Test("A bare --guard given the current document revision writes, exits 0, and hints")
    func currentDocumentRevisionOnGuard() throws {
        let fixture = try CommandFixture(fixture: "batch.pen")
        let token = try revisions(fixture, node: "Ttl01").document

        let run = try fixture.run(
            "set", fixture.file.path, "Canvas/Title", "kind.content=Hello", "--guard", token
        )

        #expect(run.status == 0)
        #expect(try title(fixture) == "Hello")
        #expect(run.stderr.contains("--guard \(token) is the document's revision"))
        #expect(run.stderr.contains("any foreign write anywhere"))
    }

    @Test("Every verb that takes --rev accepts the current document revision")
    func everyVerbAcceptsIt() throws {
        let invocations: [[String]] = [
            ["add", "Canvas", "-F", "-"],
            ["cp", "Canvas/Title", "Canvas"],
            ["mv", "Canvas/Title", "Board"],
            ["rm", "Canvas/Title"],
            ["override", "Board/Chip/Label", "content=Hi"],
            ["replace", "Canvas/Title", "-F", "-"],
        ]
        for invocation in invocations {
            let fixture = try CommandFixture(fixture: "batch.pen")
            let token = try revisions(fixture, node: "Ttl01").document
            var arguments = [invocation[0], fixture.file.path] + invocation.dropFirst()
            arguments += ["--rev", token]
            let subtree = Data(#"{"type":"text","name":"Title","content":"x"}"#.utf8)
            let run = try fixture.run(arguments, stdin: subtree)

            #expect(run.status == 0, "\(invocation.joined(separator: " ")) exited \(run.status): \(run.stderr)")
            #expect(run.stderr.contains("document's revision"), "\(invocation[0]): \(run.stderr)")
        }
    }

    @Test("Under --dry-run the hint does not claim the write went ahead")
    func dryRunHintClaimsNoWrite() throws {
        let fixture = try CommandFixture(fixture: "batch.pen")
        let token = try revisions(fixture, node: "Ttl01").document
        let before = try Data(contentsOf: fixture.file)

        let run = try fixture.run(
            "set", fixture.file.path, "Canvas/Title", "kind.content=Hello", "--rev", token, "--dry-run"
        )

        #expect(run.status == 0)
        #expect(try Data(contentsOf: fixture.file) == before)
        #expect(run.stderr.contains("--rev \(token) is the document's revision"))
        #expect(!run.stderr.contains("went ahead"))
    }

    @Test("An atomic batch that fails writes nothing, and the guard's hint does not say it did")
    func failedBatchHintClaimsNoWrite() throws {
        let fixture = try CommandFixture(fixture: "batch.pen")
        let token = try revisions(fixture, node: "Ttl01").document
        let ops = Data("""
        {"op":"set","target":"Canvas/Title","props":{"kind.content":"Hi"},"guard":"\(token)"}
        {"op":"set","target":"Canvas/Nope","props":{"kind.content":"Hi"}}
        """.utf8)
        let before = try Data(contentsOf: fixture.file)

        let run = try fixture.run(["apply", fixture.file.path, "-F", "-", "--atomic"], stdin: ops)

        #expect(run.status != 0)
        #expect(try Data(contentsOf: fixture.file) == before)
        #expect(run.stderr.contains("--guard \(token) is the document's revision"))
        #expect(!run.stderr.contains("went ahead"))
    }

    @Test("apply --json keeps stdout one JSON document; the hint goes to stderr")
    func applyJSONHintOnStderr() throws {
        let fixture = try CommandFixture(fixture: "batch.pen")
        let token = try revisions(fixture, node: "Ttl01").document
        let ops = Data(#"{"op":"set","target":"Canvas/Title","props":{"kind.content":"Hi"},"rev":"\#(token)"}"#.utf8)

        let run = try fixture.run(["apply", fixture.file.path, "-F", "-", "--json"], stdin: ops)

        #expect(run.status == 0)
        let report = try JSONDecoder().decode(BatchReport.self, from: Data(run.stdout.utf8))
        #expect(report.lines[0].revisionHints == [RevisionHint(option: .rev, token: token)])
        #expect(run.stderr.contains("--rev \(token) is the document's revision"))
    }

    @Test("An explicit --guard <node>=<document revision> is held to the node")
    func explicitGuardIsHeldToTheNode() throws {
        let fixture = try CommandFixture(fixture: "batch.pen")
        let token = try revisions(fixture, node: "Ttl01").document
        let before = try Data(contentsOf: fixture.file)

        let run = try fixture.run(
            "set", fixture.file.path, "Canvas/Title", "kind.content=Hello", "--guard", "Ttl01=\(token)"
        )

        #expect(run.status == ExitCode.conflict.rawValue)
        #expect(!run.stderr.contains("hint:"))
        #expect(try Data(contentsOf: fixture.file) == before)
    }

    @Test("A node revision stays silent: the hint is only for the document's")
    func nodeRevisionIsQuiet() throws {
        let fixture = try CommandFixture(fixture: "batch.pen")
        let token = try revisions(fixture, node: "Ttl01").node

        let run = try fixture.run(
            "set", fixture.file.path, "Canvas/Title", "kind.content=Hello", "--rev", token
        )

        #expect(run.status == 0)
        #expect(run.stderr.isEmpty)
    }

    // MARK: - Stale: refused, with the token named

    @Test("A stale document revision on --rev fails and says what the token was")
    func staleDocumentRevisionOnRev() throws {
        let fixture = try CommandFixture(fixture: "batch.pen")
        let token = try revisions(fixture, node: "Ttl01").document
        let foreign = try fixture.run(
            "set", fixture.file.path, "Canvas/Cards/First", "kind.width=170", "--as", "ana"
        )
        #expect(foreign.status == 0)
        let nodeRev = try revisions(fixture, node: "Ttl01").node
        let before = try Data(contentsOf: fixture.file)

        let run = try fixture.run(
            "set", fixture.file.path, "Canvas/Title", "kind.content=Hello", "--rev", token
        )

        #expect(run.status == ExitCode.conflict.rawValue)
        #expect(run.stdout.isEmpty)
        #expect(run.stderr.contains("\(token) is the document's revision"))
        #expect(run.stderr.contains("the node's rev"))
        #expect(run.stderr.contains(nodeRev))
        #expect(try Data(contentsOf: fixture.file) == before)
    }

    @Test("A stale document revision on a bare --guard fails the same way")
    func staleDocumentRevisionOnGuard() throws {
        let fixture = try CommandFixture(fixture: "batch.pen")
        let token = try revisions(fixture, node: "Ttl01").document
        let foreign = try fixture.run(
            "set", fixture.file.path, "Canvas/Cards/First", "kind.width=170", "--as", "ana"
        )
        #expect(foreign.status == 0)

        let run = try fixture.run(
            "set", fixture.file.path, "Canvas/Title", "kind.content=Hello", "--guard", token
        )

        #expect(run.status == ExitCode.conflict.rawValue)
        #expect(run.stderr.contains("\(token) is the document's revision"))
        #expect(run.stderr.contains("the node's rev"))
    }

    @Test("A token that never was a document revision gets the plain conflict")
    func unknownTokenIsPlain() throws {
        let fixture = try CommandFixture(fixture: "batch.pen")

        let run = try fixture.run(
            "set", fixture.file.path, "Canvas/Title", "kind.content=Hello", "--rev", "0000000000000000"
        )

        #expect(run.status == ExitCode.conflict.rawValue)
        #expect(!run.stderr.contains("document's revision"))
    }

    // MARK: - What the help says

    @Test("tree --help sends --rev to the node's rev, not the header's")
    func treeHelpPointsAtTheNodeRev() throws {
        let fixture = try CommandFixture(fixture: "batch.pen")
        let help = try fixture.run("tree", "--help").stdout
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")

        #expect(!help.contains("quote it back with --rev"))
        #expect(help.contains("quote a node's `rev`"))
    }

    @Test("The top-level help and the design topic point --rev at the node rev")
    func topLevelHelpPointsAtTheNodeRev() throws {
        let fixture = try CommandFixture(fixture: "batch.pen")
        let top = try fixture.run("--help").stdout
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let design = try fixture.run("help", "design").stdout

        #expect(!top.contains("header line carries the revision to quote back"))
        #expect(!design.contains("# addresses, and the revision"))
        #expect(design.contains("--rev <node rev>"))
    }
}
