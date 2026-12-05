//
//  RevisionVocabularyProbeTests.swift
//  WoodcaseCommandTests
//

import Foundation
import Testing
import Woodcase
@testable import WoodcaseCommandCore

/// Review probes for the revision vocabulary: the printed values, not just the labels.
///
/// `RevisionVocabularyTests` proves each read prints `docrev <current>`. These prove the
/// same for the writes (a write prints the document revision it *left*, never the one
/// before), that `get`'s node revision is the token `--rev` takes at an address inside
/// an instance, and what a refused `--guard document=` names.
@Suite("revision vocabulary probes")
struct RevisionVocabularyProbeTests {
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

    @MainActor
    @Test("group prints the wrapper's rev beside the docrev, as every write does",
          .disabled("3FPabh — group, ungroup, paste and scale print docrev but no node rev (spec: every write prints both)"))
    func groupPrintsRev() throws {
        let fixture = try CommandFixture(fixture: "batch.pen")
        let run = try fixture.run("group", fixture.file.path, "Cd101", "Cd201", "--as", "ana")
        #expect(run.stdoutLines.contains { $0.hasPrefix("rev  ") }, "\(run.stdout)")
    }

    @MainActor
    @Test("apply --json carries no bare `revision` key",
          .disabled("3FPabh — apply --json lines keep isRevisionConflict and revisionHints"))
    func applyJSONHasNoBareRevisionKey() throws {
        let fixture = try CommandFixture(fixture: "batch.pen")
        let batch = fixture.root.appendingPathComponent("stale.jsonl")
        try Data(#"{"op":"set","target":"Title","props":{"common.opacity":0.5},"rev":"aaaaaaaaaaaaaaaa"}"#.utf8)
            .write(to: batch)
        let run = try fixture.run("apply", fixture.file.path, "-F", batch.path, "--as", "ana", "--json")
        #expect(!run.stdout.contains("Revision"), "\(run.stdout)")
    }
}
