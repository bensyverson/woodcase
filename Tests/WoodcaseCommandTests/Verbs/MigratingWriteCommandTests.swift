//
//  MigratingWriteCommandTests.swift
//  WoodcaseCommandTests
//

import Foundation
import Testing
@testable import WoodcaseCommandCore

/// A write verb on a file older than the model writes the whole file in the current
/// format, so whatever the read's migration dropped is dropped from disk. The verb says
/// so on standard error, in the words `woodcase migrate` uses.
@Suite("A write that migrates says what it dropped")
struct MigratingWriteCommandTests {
    /// A 2.21 file whose prompt carries everything the 2.22 migration drops.
    private static let promptFile = """
    {"version": "2.21", "children": [
        {"id": "Pr01", "type": "prompt", "content": "Make it primary", "model": "claude-opus",
         "metadata": {"type": "woodcase", "woodcase": {"state": "queued", "requestedBy": "ben"}}},
        {"id": "Nt01", "type": "note", "content": "Keep me"}
    ]}
    """

    /// The same file with no prompt or context: nothing for the migration to drop.
    private static let plainFile = """
    {"version": "2.21", "children": [
        {"id": "Nt01", "type": "note", "content": "Keep me"}
    ]}
    """

    private func fixture(_ contents: String) throws -> CommandFixture {
        let fixture = try CommandFixture(fixture: "notes-comments-prompts.pen")
        try Data(contents.utf8).write(to: fixture.file)
        return fixture
    }

    /// Two different write verbs, as the argv after the file's path.
    static let verbs: [[String]] = [
        ["set", "Pr01", "common.opacity=0.5"],
        ["rm", "Nt01"],
    ]

    private func run(_ verb: [String], on fixture: CommandFixture, _ extra: [String] = []) throws -> CommandRun {
        try fixture.run([verb[0], fixture.file.path] + verb.dropFirst() + ["--as", "ana"] + extra)
    }

    @Test("A write that migrates a prompt names what it dropped", arguments: verbs)
    func reportsTheDrop(verb: [String]) throws {
        let fixture = try fixture(Self.promptFile)

        let run = try run(verb, on: fixture)

        #expect(run.status == 0, "refused: \(run.stderr)")
        #expect(run.stderr.contains("[migration] A prompt node became a note"), "stderr: \(run.stderr)")
        #expect(run.stderr.contains(#"model "claude-opus""#), "stderr: \(run.stderr)")
        #expect(run.stderr.contains(#"state "queued""#), "stderr: \(run.stderr)")
        #expect(run.stderr.contains(#"requestedBy "ben""#), "stderr: \(run.stderr)")
        #expect(run.stderr.contains("(node: Pr01)"), "stderr: \(run.stderr)")
        let written = try String(contentsOf: fixture.file, encoding: .utf8)
        #expect(!written.contains("claude-opus"))
    }

    @Test("The write reports the drop in the same line migrate prints", arguments: verbs)
    func matchesMigrate(verb: [String]) throws {
        let migrated = try fixture(Self.promptFile)
        let edited = try fixture(Self.promptFile)

        let migrate = try migrated.run("migrate", migrated.file.path, "--as", "ana")
        let write = try run(verb, on: edited)

        let expected = try #require(migrate.stderr.split(separator: "\n").first { $0.contains("[migration]") })
        // migrate prefixes each line with the file's path; a single-file verb does not.
        let line = expected.drop { $0 != " " }.dropFirst()
        #expect(write.stderr.contains(line), "stderr: \(write.stderr)")
    }

    @Test("A dry run names what the write would drop, and writes nothing", arguments: verbs)
    func dryRunReportsTheDrop(verb: [String]) throws {
        let fixture = try fixture(Self.promptFile)

        let run = try run(verb, on: fixture, ["--dry-run"])

        #expect(run.status == 0, "refused: \(run.stderr)")
        #expect(run.stderr.contains(#"model "claude-opus""#), "stderr: \(run.stderr)")
        #expect(try String(contentsOf: fixture.file, encoding: .utf8) == Self.promptFile)
    }

    @Test("A write on a file with no prompt or context says nothing new", arguments: [
        ["set", "Nt01", "common.opacity=0.5"],
        ["rm", "Nt01"],
    ])
    func silentWithoutPrompts(verb: [String]) throws {
        let fixture = try fixture(Self.plainFile)

        let run = try run(verb, on: fixture)

        #expect(run.status == 0, "refused: \(run.stderr)")
        #expect(run.stderr.isEmpty, "stderr: \(run.stderr)")
    }
}
