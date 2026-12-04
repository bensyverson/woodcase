//
//  PagesCommandTests.swift
//  WoodcaseCommandTests
//

import Foundation
import Testing
import Woodcase

/// `woodcase pages`, and `rm --move-components`, through the binary.
@Suite("The pages verbs")
struct PagesCommandTests {
    /// A component on the second page used from the first, and a third page nothing aims
    /// at, holding what a rewrite would most easily lose.
    private static let json = #"""
    {"version":"2.26","children":[
     {"type":"page","id":"pgOne","name":"Home","children":[
      {"type":"frame","id":"brd01","name":"Board","x":0,"y":0,"width":400,"height":300},
      {"type":"ref","id":"ins01","name":"Badged","ref":"cmp01","x":500,"y":0}]},
     {"type":"page","id":"pgTwo","name":"Parts","children":[
      {"type":"frame","id":"lib01","name":"Library","x":0,"y":0,"width":300,"height":300,"layout":"none","children":[
       {"type":"frame","id":"cmp01","name":"Badge","reusable":true,"x":10,"y":10,"width":80,"height":40}]}]},
     {"type":"page","id":"pgThr","name":"Quiet","metadata":{"type":"someone","k":1},"zzz":[1,2],"children":[
      {"type":"frame","id":"qfr01","name":"Hollow","x":0,"y":0,"width":10,"height":10,"children":[]}]}]}
    """#

    private struct Scratch {
        let fixture: CommandFixture
        let file: URL

        init() throws {
            fixture = try CommandFixture(fixture: "batch.pen")
            file = fixture.root.appendingPathComponent("pages.pen")
            try PenParser.encodeCanonical(PenParser.parse(PagesCommandTests.json)).write(to: file)
        }

        func run(_ command: [String]) throws -> CommandRun {
            let names = ["FILE": file.path]
            let reads = command == ["pages", "FILE"] || command == ["pages", "FILE", "--json"]
            let writer = reads ? [] : ["--as", "ana"]
            return try fixture.run(command.map { names[$0] ?? $0 } + writer)
        }

        func document() throws -> PenDocument {
            try PenParser.parse(Data(contentsOf: file))
        }

        /// Each page on its own, as the file writes it.
        func pages() throws -> [String: Data] {
            let document = try document()
            return try Dictionary(uniqueKeysWithValues: document.pages.map { page in
                try (page.id, PenParser.encodeCanonical(PenDocument(version: document.version, pages: [page])))
            })
        }
    }

    /// One page write: the command, and the pages that were there before and may differ.
    struct Write: CustomTestStringConvertible {
        var testDescription: String
        var command: [String]
        var changes: Set<String>
        var names: [String]
    }

    static let writes: [Write] = [
        Write(testDescription: "add", command: ["pages", "add", "FILE", "Extras"], changes: [], names: ["Home", "Parts", "Quiet", "Extras"]),
        Write(testDescription: "add at", command: ["pages", "add", "FILE", "Cover", "--at", "0"], changes: [], names: ["Cover", "Home", "Parts", "Quiet"]),
        Write(testDescription: "rename", command: ["pages", "rename", "FILE", "Parts", "Library"], changes: ["pgTwo"], names: ["Home", "Library", "Quiet"]),
        Write(testDescription: "mv", command: ["pages", "mv", "FILE", "Quiet", "--at", "0"], changes: [], names: ["Quiet", "Home", "Parts"]),
        Write(testDescription: "rm", command: ["pages", "rm", "FILE", "Quiet"], changes: [], names: ["Home", "Parts"]),
        Write(testDescription: "rm detaching", command: ["pages", "rm", "FILE", "Parts", "--detach"], changes: ["pgOne"], names: ["Home", "Quiet"]),
        Write(testDescription: "rm moving", command: ["pages", "rm", "FILE", "Parts", "--move-components"], changes: ["pgOne"], names: ["Home", "Quiet"]),
        Write(testDescription: "board rm moving", command: ["rm", "FILE", "Parts/Library", "--move-components"], changes: ["pgOne", "pgTwo"], names: ["Home", "Parts", "Quiet"]),
        Write(testDescription: "board rm detaching", command: ["rm", "FILE", "Parts/Library", "--detach"], changes: ["pgOne", "pgTwo"], names: ["Home", "Parts", "Quiet"]),
        Write(testDescription: "board to a page", command: ["mv", "FILE", "Parts/Library", "Home"], changes: ["pgOne", "pgTwo"], names: ["Home", "Parts", "Quiet"]),
    ]

    @Test("Each page write names what it changes and leaves every other page byte for byte", arguments: writes)
    func untouched(_ write: Write) throws {
        let scratch = try Scratch()
        let before = try scratch.pages()

        let run = try scratch.run(write.command)

        #expect(run.status == 0, "\(run.stderr)")
        let after = try scratch.pages()
        #expect(try scratch.document().pages.map { $0.name ?? "" } == write.names)
        for (id, page) in before where after[id] != nil {
            #expect((after[id] != page) == write.changes.contains(id), "\(id)")
        }
    }

    @Test("Undo puts the file back, byte for byte", arguments: writes)
    func undo(_ write: Write) throws {
        let scratch = try Scratch()
        let before = try Data(contentsOf: scratch.file)
        #expect(try scratch.run(write.command).status == 0)

        let run = try scratch.run(["undo", "FILE"])

        #expect(run.status == 0, "\(run.stderr)")
        #expect(try Data(contentsOf: scratch.file) == before)
    }

    @Test("A dry run writes nothing")
    func dryRun() throws {
        let scratch = try Scratch()
        let before = try Data(contentsOf: scratch.file)
        let run = try scratch.run(["pages", "rm", "FILE", "Parts", "--move-components", "--dry-run"])
        #expect(run.status == 0, "\(run.stderr)")
        #expect(try Data(contentsOf: scratch.file) == before)
    }

    @Test("The listing names each page, its id and its boards")
    func list() throws {
        let scratch = try Scratch()
        let run = try scratch.run(["pages", "FILE"])
        #expect(run.status == 0, "\(run.stderr)")
        #expect(run.stdout.contains("Parts  pgTwo  1 board"), "\(run.stdout)")
        #expect(run.stdout.contains("Home  pgOne  2 boards"), "\(run.stdout)")
        #expect(run.stdout.contains("revision "))
        let json = try scratch.run(["pages", "FILE", "--json"])
        #expect(json.stdout.contains(#""id" : "pgThr""#), "\(json.stdout)")
    }

    @Test("An add answers with the new page's id and the path that names it")
    func addAnswers() throws {
        let scratch = try Scratch()
        let run = try scratch.run(["pages", "add", "FILE", "Extras"])
        let id = try #require(scratch.document().pages.last?.id)
        #expect(run.stdout.contains(id), "\(run.stdout)")
        #expect(run.stdout.contains("Extras"))
    }

    @Test("A page delete that would strand instances is refused, naming both choices")
    func refused() throws {
        let scratch = try Scratch()
        let before = try Data(contentsOf: scratch.file)
        let run = try scratch.run(["pages", "rm", "FILE", "Parts"])
        #expect(run.status == 2, "\(run.stderr)")
        #expect(run.stderr.contains("--detach") && run.stderr.contains("--move-components"), "\(run.stderr)")
        #expect(try Data(contentsOf: scratch.file) == before)
    }

    @Test("Detach and move are two answers to one question", arguments: [
        ["pages", "rm", "FILE", "Parts", "--detach", "--move-components"],
        ["rm", "FILE", "cmp01", "--detach", "--move-components"],
    ])
    func both(command: [String]) throws {
        let scratch = try Scratch()
        let run = try scratch.run(command)
        #expect(run.status == 2, "\(run.stderr)")
        #expect(run.stderr.contains("--move-components"), "\(run.stderr)")
    }

    @Test("A blank name and a stale revision are refused")
    func refusals() throws {
        let scratch = try Scratch()
        #expect(try scratch.run(["pages", "add", "FILE", "  "]).status == 2)
        let stale = try scratch.run(["pages", "rename", "FILE", "Parts", "A", "--rev", "0000000000000000"])
        #expect(stale.status == 3, "\(stale.stderr)")
    }

    @Test("A stale page revision says where a page's revision is read", arguments: [
        ["pages", "rm", "FILE", "Quiet", "--rev", "0000000000000000"],
        ["pages", "rm", "FILE", "Quiet", "--guard", "0000000000000000"],
        ["pages", "rm", "FILE", "Quiet", "--guard", "pgThr=0000000000000000"],
    ])
    func staleRemedy(command: [String]) throws {
        let scratch = try Scratch()
        let run = try scratch.run(command)
        #expect(run.status == 3, "\(run.stderr)")
        #expect(run.stderr.contains("woodcase pages") && run.stderr.contains("--json"), "\(run.stderr)")
        #expect(!run.stderr.contains("woodcase get"), "\(run.stderr)")
    }
}
