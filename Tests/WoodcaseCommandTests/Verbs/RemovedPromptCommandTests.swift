//
//  RemovedPromptCommandTests.swift
//  WoodcaseCommandTests
//

import Foundation
import Testing
@testable import WoodcaseCommandCore

/// The CLI without the Run queue: no `prompts` verb, no prompt or context node type, and a
/// file that still holds one rewritten as notes.
@Suite("woodcase has no Run queue")
struct RemovedPromptCommandTests {
    private static let file = """
    {"version": "2.21", "children": [
        {"id": "Pr01", "type": "prompt", "content": "Make it primary", "model": "claude-opus",
         "metadata": {"type": "woodcase", "woodcase": {"state": "queued", "requestedBy": "ben"}}},
        {"id": "Cx01", "type": "context", "content": "Use the brand green"}
    ]}
    """

    private func fixture() throws -> CommandFixture {
        let fixture = try CommandFixture(fixture: "notes-comments-prompts.pen")
        try Data(Self.file.utf8).write(to: fixture.file)
        return fixture
    }

    @Test("There is no prompts verb, and help lists none")
    func noVerb() throws {
        let fixture = try fixture()
        let run = try fixture.run("prompts", fixture.file.path)
        #expect(run.status != 0)
        #expect(run.stdout.isEmpty, "stdout: \(run.stdout)")

        let help = try fixture.run("help")
        #expect(help.status == 0, "help refused: \(help.stderr)")
        #expect(!help.stdout.contains("prompts"), "help: \(help.stdout)")
    }

    @Test("migrate rewrites a current-version file that still holds a prompt or context")
    func migrate() throws {
        let fixture = try fixture()
        let run = try fixture.run("migrate", fixture.file.path)
        #expect(run.status == 0, "migrate refused: \(run.stderr)")

        let written = try String(contentsOf: fixture.file, encoding: .utf8)
        #expect(!written.contains(#""type": "prompt""#))
        #expect(!written.contains(#""type": "context""#))
        #expect(!written.contains("claude-opus"))
        #expect(written.contains("#AEDEFF"))
        #expect(written.contains("#DBDEE1"))
    }

    @Test("notes lists what were prompts and contexts, with their tints")
    func listsAsNotes() throws {
        let fixture = try fixture()
        let run = try fixture.run("notes", fixture.file.path)
        #expect(run.status == 0, "notes refused: \(run.stderr)")
        #expect(run.stdout.contains("#AEDEFF"))
        #expect(run.stdout.contains("#DBDEE1"))
    }

    @Test("A prompt or context cannot be added", arguments: ["prompt", "context"])
    func cannotAdd(type: String) throws {
        let fixture = try fixture()
        let node = fixture.file.deletingLastPathComponent().appendingPathComponent("node.json")
        try Data(#"{"type": "\#(type)", "name": "N"}"#.utf8).write(to: node)
        let run = try fixture.run("add", fixture.file.path, "document", "-F", node.path, "--as", "claude")
        #expect(run.status != 0, "added: \(run.stdout)")
        let written = try String(contentsOf: fixture.file, encoding: .utf8)
        #expect(written == Self.file)
    }

    @Test("schema names neither type, nor requestedBy")
    func schema() throws {
        let fixture = try fixture()
        let types = try fixture.run("schema")
        #expect(types.status == 0, "schema refused: \(types.stderr)")
        for line in types.stdoutLines {
            let word = line.split(separator: " ").first.map(String.init)
            #expect(word != "prompt" && word != "context", "line: \(line)")
        }
        let postIt = try fixture.run("schema", "postit")
        #expect(postIt.status == 0, "schema postit refused: \(postIt.stderr)")
        #expect(!postIt.stdout.contains("requestedBy"))
        #expect(!postIt.stdout.lowercased().contains("prompt"), "schema: \(postIt.stdout)")
    }
}
