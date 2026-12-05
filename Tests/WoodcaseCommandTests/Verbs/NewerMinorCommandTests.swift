//
//  NewerMinorCommandTests.swift
//  WoodcaseCommandTests
//

import ArgumentParser
import Foundation
import Testing
import Woodcase
@testable import WoodcaseCommandCore

/// A file written by a newer Pen of the same major — the first minor past the model's.
///
/// It reads with one notice and lints clean when the design is clean, and it is read-only:
/// the model is a subset of what the file may hold, so every write verb refuses it and
/// leaves its bytes alone.
@Suite("A newer-minor .pen file")
struct NewerMinorCommandTests {
    /// The version the fixtures are rewritten to declare.
    static let newer = PenFormatVersion(
        major: PenFormatVersion.current.major, minor: PenFormatVersion.current.minor + 1
    ).description

    /// A write verb, its arguments after the file, and any file it reads its body from.
    struct WriteCase: CustomTestStringConvertible {
        /// The verb, with its subcommand when it has one (`vars set`).
        let verb: [String]
        let arguments: [String]
        let body: (name: String, text: String)?

        init(verb: String..., arguments: [String], body: (name: String, text: String)? = nil) {
            self.verb = verb
            self.arguments = arguments
            self.body = body
        }

        var testDescription: String {
            verb.joined(separator: " ")
        }

        /// The whole command line against `file`, attributed.
        func commandLine(on file: URL) -> [String] {
            verb + [file.path] + arguments + ["--as", "ana"]
        }

        /// Writes the body file, if the verb reads one, beside the fixture.
        func writeBody(into fixture: CommandFixture) throws {
            guard let body else { return }
            try Data(body.text.utf8).write(to: fixture.root.appendingPathComponent(body.name))
        }
    }

    static let writes: [WriteCase] = [
        WriteCase(verb: "set", arguments: ["Canvas/Title", "kind.content=Hello"]),
        WriteCase(verb: "cp", arguments: ["Canvas/Cards/First", "Board"]),
        WriteCase(verb: "mv", arguments: ["Canvas/Title", "Board"]),
        WriteCase(verb: "rm", arguments: ["Canvas/Cards/First"]),
        WriteCase(
            verb: "add", arguments: ["Canvas", "-F", "subtree.json"],
            body: ("subtree.json", #"{"type":"frame","name":"Hero","width":10,"height":10}"#)
        ),
        WriteCase(
            verb: "apply", arguments: ["-F", "ops.jsonl"],
            body: ("ops.jsonl", #"{"op":"set","target":"Canvas/Title","props":{"kind.content":"Hi"}}"#)
        ),
        WriteCase(
            verb: "js", arguments: ["-F", "edit.js"],
            body: ("edit.js", "doc.set('Canvas/Title', { 'kind.content': 'Hello' });")
        ),
        WriteCase(verb: "vars", "set", arguments: ["gap=8"]),
        WriteCase(
            verb: "add", arguments: ["document", "-F", "root.json"],
            body: ("root.json", #"{"type":"frame","name":"Loose","width":10,"height":10}"#)
        ),
        WriteCase(
            verb: "replace", arguments: ["Canvas/Title", "-F", "swap.json"],
            body: ("swap.json", #"{"type":"frame","name":"Swap","width":10,"height":10}"#)
        ),
        WriteCase(verb: "override", arguments: ["Canvas/Title", "content=Hi"]),
        WriteCase(verb: "group", arguments: ["Canvas/Title"]),
        WriteCase(verb: "ungroup", arguments: ["Canvas/Cards"]),
        WriteCase(verb: "scale", arguments: ["Canvas/Title", "--by", "2"]),
        WriteCase(verb: "comment", arguments: ["Canvas/Title", "Too tall"]),
        WriteCase(verb: "reply", arguments: ["thread", "Agreed"]),
        WriteCase(verb: "resolve", arguments: ["thread"]),
        WriteCase(verb: "vars", "rm", arguments: ["gap"]),
        WriteCase(verb: "vars", "axis", "add", arguments: ["mode=light,dark"]),
        WriteCase(verb: "imports", "set", arguments: ["K", "kit.lib.pen"]),
        WriteCase(verb: "imports", "rm", arguments: ["K"]),
    ]

    /// Copies `batch.pen` and rewrites its declared version.
    static func fixture(declaring version: String) throws -> CommandFixture {
        let fixture = try CommandFixture(fixture: "batch.pen")
        let text = try String(contentsOf: fixture.file, encoding: .utf8)
        let rewritten = text.replacingOccurrences(of: #""version": "2.17""#, with: #""version": "\#(version)""#)
        #expect(rewritten != text, "batch.pen no longer declares 2.17; update this helper")
        try rewritten.write(to: fixture.file, atomically: true, encoding: .utf8)
        return fixture
    }

    /// The `version` the file on disk declares.
    static func declaredVersion(of url: URL) throws -> String? {
        let object = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]
        return object?["version"] as? String
    }

    // MARK: - Writes

    /// Expects `run` to be a refusal naming `file` and both versions.
    private static func expectRefusal(
        _ run: CommandRun, naming file: URL, sourceLocation: SourceLocation = #_sourceLocation
    ) {
        #expect(run.status == ExitCode.targetFailure.rawValue, "\(run.stdout)\(run.stderr)", sourceLocation: sourceLocation)
        for part in ["Cannot write \(file.path)", "format \(newer)", PenDocument.currentFormatVersion, "newer minor", "read-only"] {
            #expect(run.stderr.contains(part), "missing \(part) in \(run.stderr)", sourceLocation: sourceLocation)
        }
    }

    @Test("Every write verb refuses, naming the file and both versions, and changes no byte", arguments: writes)
    func writesAreRefused(_ write: WriteCase) throws {
        let fixture = try Self.fixture(declaring: Self.newer)
        try write.writeBody(into: fixture)
        let before = try Data(contentsOf: fixture.file)

        let run = try fixture.run(write.commandLine(on: fixture.file))

        Self.expectRefusal(run, naming: fixture.file)
        #expect(run.stderr.contains("woodcase tree"))
        #expect(run.stderr.contains("update Woodcase to a build that writes \(Self.newer)"))
        #expect(try Data(contentsOf: fixture.file) == before)
    }

    @Test("paste refuses")
    func pasteIsRefused() throws {
        let fixture = try CommandFixture(fixture: "batch.pen")
        let clip = try fixture.run("clip", fixture.file.path, "Canvas/Title", "--json")
        try #require(clip.status == 0, "\(clip.stderr)")
        try Data(clip.stdout.utf8).write(to: fixture.root.appendingPathComponent("clip.json"))
        let text = try String(contentsOf: fixture.file, encoding: .utf8)
        try text.replacingOccurrences(of: #""version": "2.17""#, with: #""version": "\#(Self.newer)""#)
            .write(to: fixture.file, atomically: true, encoding: .utf8)
        try #require(try Self.declaredVersion(of: fixture.file) == Self.newer)
        let before = try Data(contentsOf: fixture.file)

        let run = try fixture.run("paste", fixture.file.path, "clip.json", "--as", "ana")

        Self.expectRefusal(run, naming: fixture.file)
        #expect(try Data(contentsOf: fixture.file) == before)
    }

    @Test("undo refuses, even of a write made before the file moved on")
    func undoIsRefused() throws {
        let fixture = try CommandFixture(fixture: "batch.pen")
        try #require(try fixture.run("set", fixture.file.path, "Canvas/Title", "kind.content=Hi", "--as", "ana").status == 0)
        let text = try String(contentsOf: fixture.file, encoding: .utf8)
        try text.replacingOccurrences(
            of: #""version": "\#(PenDocument.currentFormatVersion)""#, with: #""version": "\#(Self.newer)""#
        ).write(to: fixture.file, atomically: true, encoding: .utf8)
        try #require(try Self.declaredVersion(of: fixture.file) == Self.newer)
        let before = try Data(contentsOf: fixture.file)

        let run = try fixture.run("undo", fixture.file.path, "--as", "ana")

        Self.expectRefusal(run, naming: fixture.file)
        #expect(try Data(contentsOf: fixture.file) == before)
    }

    @Test("A dry run is refused too: the write it rehearses would be")
    func dryRunIsRefused() throws {
        let fixture = try Self.fixture(declaring: Self.newer)

        let run = try fixture.run("set", fixture.file.path, "Canvas/Title", "kind.content=Hi", "--dry-run")

        Self.expectRefusal(run, naming: fixture.file)
    }

    @Test("migrate refuses it, forced, rehearsed or not", arguments: [[], ["--force"], ["--dry-run"], ["--force", "--dry-run"]])
    func migrateRefuses(flags: [String]) throws {
        let fixture = try Self.fixture(declaring: Self.newer)
        let before = try Data(contentsOf: fixture.file)

        let run = try fixture.run(["migrate", fixture.file.path] + flags)

        Self.expectRefusal(run, naming: fixture.file)
        #expect(run.stdout.contains("1 failed"))
        #expect(try Data(contentsOf: fixture.file) == before)
    }

    @Test("bundle refuses, and the .pen stays where it is")
    func bundleIsRefused() throws {
        let fixture = try Self.fixture(declaring: Self.newer)
        let before = try Data(contentsOf: fixture.file)

        let run = try fixture.run("bundle", fixture.file.path, "--as", "ana")

        Self.expectRefusal(run, naming: fixture.file)
        #expect(try Data(contentsOf: fixture.file) == before)
        #expect(!FileManager.default.fileExists(atPath: fixture.root.appendingPathComponent("batch.umbra").path))
    }

    @Test("unbundle and embed refuse a newer-minor bundle", arguments: ["unbundle", "embed"])
    func bundleVerbsAreRefused(verb: String) throws {
        let fixture = try Self.fixture(declaring: Self.newer)
        let bundle = fixture.root.appendingPathComponent("Design.umbra")
        try FileManager.default.createDirectory(at: bundle, withIntermediateDirectories: true)
        let document = bundle.appendingPathComponent("document.pen")
        try FileManager.default.copyItem(at: fixture.file, to: document)
        let before = try Data(contentsOf: document)

        let run = try fixture.run(verb, bundle.path, "--as", "ana")

        #expect(run.status == ExitCode.targetFailure.rawValue, "\(run.stdout)\(run.stderr)")
        #expect(run.stderr.contains("newer minor"), "\(run.stderr)")
        #expect(run.stderr.contains("read-only"))
        #expect(try Data(contentsOf: document) == before)
        #expect(!FileManager.default.fileExists(atPath: fixture.root.appendingPathComponent("Design").path))
    }

    // MARK: - Reads

    @Test("get, find and clip read it", arguments: [
        ["get", "Canvas/Title"], ["find", "r => r.type === 'text'"], ["clip", "Canvas/Title"],
    ])
    func readsWork(_ arguments: [String]) throws {
        let fixture = try Self.fixture(declaring: Self.newer)
        var command = arguments
        command.insert(fixture.file.path, at: 1)

        let run = try fixture.run(command)

        #expect(run.status == 0, "\(run.stderr)")
        #expect(!run.stdout.isEmpty)
        #expect(run.stderr.contains("read-only"))
    }

    @Test("lint exits 0 on a clean newer-minor file")
    func lintIsCleanOnANewerMinor() throws {
        let fixture = try CommandFixture(fixture: "batch.pen")
        let clean = fixture.root.appendingPathComponent("clean.pen")
        try Data(#"""
        {"version": "\#(Self.newer)", "children": [{"type": "page", "id": "page", "name": "Page 1", "children": [{"id": "Box01", "name": "Box", "type": "frame", "x": 0, "y": 0, "width": 10, "height": 10}]}]}
        """#.utf8).write(to: clean)

        let run = try fixture.run("lint", clean.path)

        #expect(run.status == 0, "\(run.stdout)\(run.stderr)")
        #expect(run.stdout.isEmpty)
    }

    @Test("lint --severity notice shows the notice and still exits 0")
    func lintShowsTheNoticeOnRequest() throws {
        let fixture = try CommandFixture(fixture: "batch.pen")
        let clean = fixture.root.appendingPathComponent("clean.pen")
        try Data(#"""
        {"version": "\#(Self.newer)", "children": [{"type": "page", "id": "page", "name": "Page 1", "children": [{"id": "Box01", "name": "Box", "type": "frame", "x": 0, "y": 0, "width": 10, "height": 10}]}]}
        """#.utf8).write(to: clean)

        let run = try fixture.run("lint", clean.path, "--severity", "notice")

        #expect(run.status == 0, "\(run.stdout)\(run.stderr)")
        // Row shape (leaf 3HsmAU): lint rows are `severity  check  "message"  path  id` under a header.
        #expect(run.stdoutLines.dropFirst().first?.hasPrefix("notice  pipeline") == true)
        #expect(run.stdout.contains(Self.newer))
    }

    @Test("tree reads a newer minor and says so on stderr")
    func treeNamesTheNewerMinor() throws {
        let fixture = try Self.fixture(declaring: Self.newer)

        let run = try fixture.run("tree", fixture.file.path)

        #expect(run.status == 0, "\(run.stderr)")
        #expect(run.stdout.contains("Canvas"))
        #expect(run.stderr.contains("notice: [migration]"))
        #expect(run.stderr.contains(Self.newer))
    }

    @Test("render --strict does not fail on the notice")
    func strictRenderIgnoresTheNotice() throws {
        let fixture = try CommandFixture(fixture: "batch.pen")
        let clean = fixture.root.appendingPathComponent("clean.pen")
        try Data(#"""
        {"version": "\#(Self.newer)", "children": [{"type": "page", "id": "page", "name": "Page 1", "children": [{"id": "Box01", "name": "Box", "type": "frame", "x": 0, "y": 0, "width": 10, "height": 10, "fill": "#FF0000"}]}]}
        """#.utf8).write(to: clean)

        let run = try fixture.run("render", clean.path, "--strict", "--output-dir", fixture.root.path)

        #expect(run.status == 0, "\(run.stderr)")
        #expect(run.stderr.contains("notice: [migration]"))
    }
}
