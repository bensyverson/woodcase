//
//  RevisionVocabularyTests.swift
//  WoodcaseCommandTests
//

import Foundation
import Testing
import Woodcase
@testable import WoodcaseCommandCore

/// The one revision vocabulary (project/2026-12-05-revision-vocabulary.md): in text, `rev`
/// is a node's revision — the token `--rev` wants — and `docrev` is the document's; in
/// JSON, `nodeRevision` and `documentRevision`. The bare word `revision` and the write
/// label `document` are gone.
@Suite("revision vocabulary")
struct RevisionVocabularyTests {
    /// One read, as the argv after the program name, against a named fixture.
    struct Read: CustomStringConvertible {
        let name: String
        let fixture: String
        let argv: [String]

        var description: String {
            name
        }
    }

    static let reads: [Read] = [
        Read(name: "tree", fixture: "batch.pen", argv: ["tree", "@file"]),
        Read(name: "find", fixture: "batch.pen", argv: ["find", "@file", "r => r.type === 'text'"]),
        Read(name: "get", fixture: "batch.pen", argv: ["get", "@file", "Title"]),
        Read(name: "lint", fixture: "batch.pen", argv: ["lint", "@file", "--severity", "notice"]),
        Read(name: "vars", fixture: "banking.pen", argv: ["vars", "list", "@file"]),
        Read(name: "imports", fixture: "imports.pen", argv: ["imports", "@file"]),
        Read(name: "themes", fixture: "banking.pen", argv: ["themes", "@file"]),
        Read(name: "pages", fixture: "batch.pen", argv: ["pages", "@file"]),
        Read(name: "components", fixture: "batch.pen", argv: ["components", "@file"]),
        Read(name: "comments", fixture: "notes-comments-prompts.pen", argv: ["comments", "@file"]),
        Read(name: "notes", fixture: "notes-comments-prompts.pen", argv: ["notes", "@file"]),
    ]

    @MainActor
    @Test("Every read prints the document's revision as `docrev`, never `revision`", arguments: reads)
    func readsPrintDocrev(read: Read) throws {
        let fixture = try CommandFixture(fixture: read.fixture)
        let run = try fixture.run(read.argv.map { $0 == "@file" ? fixture.file.path : $0 })
        let expected = try EditableDocument(from: PenParser.parse(contentsOf: fixture.file)).documentRevision

        #expect(run.stdoutLines.contains { $0 == "docrev  \(expected)" || $0.hasPrefix("docrev \(expected)") },
                "\(read.name) printed no docrev line: \(run.stdout)")
        #expect(!run.stdoutLines.contains { $0.hasPrefix("revision ") }, "\(read.name) still says `revision`")
    }

    @MainActor
    @Test("Every read's JSON names the document revision `documentRevision`, with no `revision` key",
          arguments: reads.filter { !["themes", "lint"].contains($0.name) })
    func readsNameDocumentRevisionInJSON(read: Read) throws {
        let fixture = try CommandFixture(fixture: read.fixture)
        let run = try fixture.run(read.argv.map { $0 == "@file" ? fixture.file.path : $0 } + ["--json"])
        let expected = try EditableDocument(from: PenParser.parse(contentsOf: fixture.file)).documentRevision

        let object = try #require(
            JSONSerialization.jsonObject(with: Data(run.stdout.utf8)) as? [String: Any],
            "\(read.name) --json is not an object: \(run.stdout)"
        )
        #expect(object["documentRevision"] as? String == expected)
        #expect(object["revision"] == nil)
    }

    @MainActor
    @Test("A write names the node `rev` and the file `docrev`, and not `document`")
    func writesPrintRevAndDocrev() throws {
        let fixture = try CommandFixture(fixture: "batch.pen")
        let run = try fixture.run("set", fixture.file.path, "Title", "common.opacity=0.5", "--as", "ana")
        #expect(run.status == 0, "\(run.stderr)")
        #expect(run.stdoutLines.contains { $0.hasPrefix("rev  ") })
        #expect(run.stdoutLines.contains { $0.hasPrefix("docrev  ") })
        #expect(!run.stdoutLines.contains { $0.hasPrefix("document  ") })
    }

    @MainActor
    @Test("Document-level writes carry `documentRevision` in JSON and `docrev` in text")
    func documentWritesUseDocumentRevision() throws {
        let fixture = try CommandFixture(fixture: "batch.pen")
        let grouped = try fixture.run("group", fixture.file.path, "Canvas/Title", "--as", "ana", "--json")
        #expect(grouped.status == 0, "\(grouped.stderr)")
        let object = try #require(JSONSerialization.jsonObject(with: Data(grouped.stdout.utf8)) as? [String: Any])
        #expect(object["documentRevision"] is String)
        #expect(object["revision"] == nil)

        let scaled = try fixture.run("scale", fixture.file.path, "Canvas", "--by", "2", "--as", "ana")
        #expect(scaled.stdoutLines.last?.hasPrefix("docrev  ") == true, "\(scaled.stdout)")
    }

    @MainActor
    @Test("undo --json names the document revision it left behind `documentRevision`")
    func undoJSON() throws {
        let fixture = try CommandFixture(fixture: "batch.pen")
        _ = try fixture.run("set", fixture.file.path, "Title", "common.opacity=0.5", "--as", "ana")
        let run = try fixture.run("undo", fixture.file.path, "--as", "ana", "--json")
        let object = try #require(JSONSerialization.jsonObject(with: Data(run.stdout.utf8)) as? [String: Any])
        #expect(object["documentRevision"] is String)
        #expect(object["revision"] == nil)
    }

    @MainActor
    @Test("A stale --rev that is a docrev says `docrev` and `rev`, not `revision`")
    func staleHintUsesTheVocabulary() throws {
        let fixture = try CommandFixture(fixture: "batch.pen")
        let token = try EditableDocument(from: PenParser.parse(contentsOf: fixture.file)).documentRevision
        _ = try fixture.run("set", fixture.file.path, "Title", "common.opacity=0.5", "--as", "ana")
        let run = try fixture.run("set", fixture.file.path, "Title", "common.opacity=0.2", "--rev", token, "--as", "ana")
        #expect(run.status != 0)
        #expect(run.stderr.contains("\(token) is a docrev"), "\(run.stderr)")
        #expect(!run.stderr.contains("document's revision"), "\(run.stderr)")
    }
}
