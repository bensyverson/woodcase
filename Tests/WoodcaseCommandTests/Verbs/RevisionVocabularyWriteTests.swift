//
//  RevisionVocabularyWriteTests.swift
//  WoodcaseCommandTests
//

import Foundation
import Testing
import Woodcase
@testable import WoodcaseCommandCore

/// Pins the revision vocabulary: the printed values, not just the labels.
///
/// `RevisionVocabularyTests` proves each read prints `docrev <current>`. These prove the
/// same for the writes (a write prints the document revision it *left*, never the one
/// before), that `get`'s node revision is the token `--rev` takes at an address inside
/// an instance, and what a refused `--guard document=` names.
@Suite("revision vocabulary writes")
struct RevisionVocabularyWriteTests {
    /// One write, as the argv after the program name, against a named fixture.
    struct Write: CustomStringConvertible {
        let name: String
        let fixture: String
        let argv: [String]

        var description: String {
            name
        }
    }

    static let writes: [Write] = [
        Write(name: "set", fixture: "batch.pen", argv: ["set", "@file", "Title", "common.opacity=0.5"]),
        Write(name: "rm", fixture: "batch.pen", argv: ["rm", "@file", "Cd201"]),
        Write(name: "group", fixture: "batch.pen", argv: ["group", "@file", "Cd101", "Cd201"]),
        Write(name: "scale", fixture: "batch.pen", argv: ["scale", "@file", "Canvas", "--by", "2"]),
        Write(name: "comment", fixture: "batch.pen", argv: ["comment", "@file", "Title", "hello"]),
        Write(name: "pages add", fixture: "batch.pen", argv: ["pages", "add", "@file", "Second"]),
        Write(name: "override", fixture: "batch.pen", argv: ["override", "@file", "Chi01/Lbl01", "content=Hi"]),
        Write(name: "vars set", fixture: "batch.pen", argv: ["vars", "set", "@file", "probe=1"]),
    ]

    @MainActor
    @Test("A write prints the docrev the file has afterwards, not the one before", arguments: writes)
    func writePrintsTheNewDocrev(write: Write) throws {
        let fixture = try CommandFixture(fixture: write.fixture)
        let before = try EditableDocument(from: PenParser.parse(contentsOf: fixture.file)).documentRevision
        let run = try fixture.run(write.argv.map { $0 == "@file" ? fixture.file.path : $0 } + ["--as", "ana"])
        #expect(run.status == 0, "\(run.stderr)")
        let after = try EditableDocument(from: PenParser.parse(contentsOf: fixture.file)).documentRevision
        let printed = run.stdoutLines.last { $0.hasPrefix("docrev  ") }.map { String($0.dropFirst("docrev  ".count)) }

        #expect(after != before)
        #expect(printed == after, "\(write.name) printed \(printed ?? "nothing"); the file is at \(after)")
    }

    @MainActor
    @Test("An address inside a nested instance reports the outer ref's rev, and --rev accepts it")
    func nodeRevisionInsideAnInstanceIsWhatRevTakes() throws {
        let fixture = try CommandFixture(fixture: "addressing-nested-instance.pen")
        let outer = try fixture.run("get", fixture.file.path, "Card1", "--json")
        let inner = try fixture.run("get", fixture.file.path, "Card1/Btn02/Lbl02", "--json")
        let outerObject = try #require(JSONSerialization.jsonObject(with: Data(outer.stdout.utf8)) as? [String: Any])
        let innerObject = try #require(JSONSerialization.jsonObject(with: Data(inner.stdout.utf8)) as? [String: Any])
        let rev = try #require(innerObject["nodeRevision"] as? String)

        #expect(rev == outerObject["nodeRevision"] as? String)
        #expect(innerObject["documentRevision"] as? String != rev)

        let write = try fixture.run(
            "override", fixture.file.path, "Card1/Btn02/Lbl02", "content=Z", "--rev", rev, "--as", "ana"
        )
        #expect(write.status == 0, "\(write.stderr)")
        #expect(!write.stderr.contains("is a docrev"), "\(write.stderr)")
    }

    @MainActor
    @Test("A malformed document guard names the token it wants as a docrev")
    func malformedDocumentGuardNamesDocrev() throws {
        let fixture = try CommandFixture(fixture: "batch.pen")
        let run = try fixture.run(
            "set", fixture.file.path, "Title", "common.opacity=0.5", "--guard", "document=zz", "--as", "ana"
        )
        #expect(run.status == 2)
        #expect(run.stderr.contains("docrev"), "\(run.stderr)")
        #expect(!run.stderr.contains("is not a rev"), "\(run.stderr)")
    }

    /// The node `rev` the file holds for `id`, read back from the written file.
    private func storedRev(of id: String, in fixture: CommandFixture) throws -> String {
        let document = try EditableDocument(from: PenParser.parse(contentsOf: fixture.file))
        return try #require(document.revision(of: id))
    }

    @MainActor
    @Test("group prints the wrapper's rev beside the docrev, in text and JSON")
    func groupPrintsRev() throws {
        let fixture = try CommandFixture(fixture: "batch.pen")
        let run = try fixture.run("group", fixture.file.path, "Cd101", "Cd201", "--as", "ana", "--json")
        let object = try #require(JSONSerialization.jsonObject(with: Data(run.stdout.utf8)) as? [String: Any])
        let id = try #require(object["id"] as? String)
        let expected = try storedRev(of: id, in: fixture)
        #expect(object["nodeRevision"] as? String == expected, "\(run.stdout)")

        let text = try CommandFixture(fixture: "batch.pen")
        let plain = try text.run("group", text.file.path, "Cd101", "Cd201", "--as", "ana")
        let wrapper = try #require(plain.stdoutLines.first?.split(separator: " ").last.map(String.init))
        #expect(try plain.stdoutLines.contains("rev  \(storedRev(of: wrapper, in: text))"), "\(plain.stdout)")
        #expect(plain.stdoutLines.last?.hasPrefix("docrev  ") == true)
    }

    /// The `nodes` entries of a `--json` report, as (id, nodeRevision) pairs in order.
    private func nodeEntries(_ stdout: String) throws -> [(id: String, rev: String)] {
        let object = try #require(JSONSerialization.jsonObject(with: Data(stdout.utf8)) as? [String: Any])
        let nodes = try #require(object["nodes"] as? [[String: Any]], "\(stdout)")
        #expect(object["nodeRevision"] == nil, "\(stdout)")
        return try nodes.map { try (#require($0["id"] as? String), #require($0["nodeRevision"] as? String)) }
    }

    @MainActor
    @Test("ungroup prints each child's rev, in text and as a per-node nodeRevision in JSON")
    func ungroupPrintsRevs() throws {
        let fixture = try CommandFixture(fixture: "batch.pen")
        let grouped = try fixture.run("group", fixture.file.path, "Cd101", "Cd201", "--as", "ana", "--json")
        let wrapper = try #require(
            (JSONSerialization.jsonObject(with: Data(grouped.stdout.utf8)) as? [String: Any])?["id"] as? String
        )
        let run = try fixture.run("ungroup", fixture.file.path, "#\(wrapper)", "--as", "ana")
        for id in ["Cd101", "Cd201"] {
            let rev = try storedRev(of: id, in: fixture)
            #expect(run.stdoutLines.contains("rev  \(id)  \(rev)"), "\(run.stdout)")
        }
        #expect(run.stdoutLines.last?.hasPrefix("docrev  ") == true)

        _ = try fixture.run("undo", fixture.file.path, "--as", "ana")
        let json = try fixture.run("ungroup", fixture.file.path, "#\(wrapper)", "--as", "ana", "--json")
        let entries = try nodeEntries(json.stdout)
        #expect(entries.map(\.id) == ["Cd101", "Cd201"])
        for entry in entries {
            let rev = try storedRev(of: entry.id, in: fixture)
            #expect(entry.rev == rev, "\(json.stdout)")
        }
    }

    @MainActor
    @Test("scale prints each named node's rev, in text and as a per-node nodeRevision in JSON")
    func scalePrintsRevs() throws {
        let fixture = try CommandFixture(fixture: "batch.pen")
        let run = try fixture.run("scale", fixture.file.path, "Cd101", "Cd201", "--by", "2", "--as", "ana")
        for id in ["Cd101", "Cd201"] {
            let rev = try storedRev(of: id, in: fixture)
            #expect(run.stdoutLines.contains("rev  \(id)  \(rev)"), "\(run.stdout)")
        }
        #expect(run.stdoutLines.last?.hasPrefix("docrev  ") == true)

        let json = try fixture.run("scale", fixture.file.path, "Cd101", "Cd201", "--by", "2", "--as", "ana", "--json")
        let entries = try nodeEntries(json.stdout)
        #expect(entries.map(\.id) == ["Cd101", "Cd201"])
        for entry in entries {
            let rev = try storedRev(of: entry.id, in: fixture)
            #expect(entry.rev == rev, "\(json.stdout)")
        }
    }

    @MainActor
    @Test("paste prints each pasted root's rev, in text and as a per-node nodeRevision in JSON")
    func pastePrintsRevs() throws {
        let fixture = try CommandFixture(fixture: "clip.pen")
        let clipRun = try fixture.run("clip", fixture.file.path, "BtnI", "--json")
        let clip = fixture.root.appendingPathComponent("clip.json")
        try Data(clipRun.stdout.utf8).write(to: clip)

        let run = try fixture.run("paste", fixture.file.path, clip.path, "--into", "Page/Card", "--as", "ana", "--json")
        let object = try #require(JSONSerialization.jsonObject(with: Data(run.stdout.utf8)) as? [String: Any])
        let roots = try #require(object["insertedRootIDs"] as? [String])
        let entries = try nodeEntries(run.stdout)
        #expect(entries.map(\.id) == roots)
        for entry in entries {
            let rev = try storedRev(of: entry.id, in: fixture)
            #expect(entry.rev == rev, "\(run.stdout)")
        }

        let plain = try fixture.run("paste", fixture.file.path, clip.path, "--into", "Page/Card", "--as", "ana")
        let id = try #require(plain.stdoutLines.first?.split(separator: " ").last.map(String.init))
        let rev = try storedRev(of: id, in: fixture)
        #expect(plain.stdoutLines.contains("rev  \(id)  \(rev)"), "\(plain.stdout)")
        #expect(plain.stdoutLines.last?.hasPrefix("docrev  ") == true)
    }

    @MainActor
    @Test("apply --json names a stale line `isRevConflict`, with no bare `Revision` key")
    func applyJSONHasNoBareRevisionKey() throws {
        let fixture = try CommandFixture(fixture: "batch.pen")
        let batch = fixture.root.appendingPathComponent("stale.jsonl")
        try Data(#"{"op":"set","target":"Title","props":{"common.opacity":0.5},"rev":"aaaaaaaaaaaaaaaa"}"#.utf8)
            .write(to: batch)
        let run = try fixture.run("apply", fixture.file.path, "-F", batch.path, "--as", "ana", "--json")
        #expect(!run.stdout.contains("isRevisionConflict") && !run.stdout.contains("revisionHints"), "\(run.stdout)")
        #expect(run.stdout.contains("isRevConflict"), "\(run.stdout)")
    }
}
