//
//  MultiPageWriteTests.swift
//  WoodcaseCommandTests
//

import Foundation
import Testing
import Woodcase

/// Every write verb on a file of several pages: what it names changes, and every other
/// page is written back byte for byte.
@Suite("Writes to a file of several pages")
struct MultiPageWriteTests {
    /// A component on the second page, used from the first and the third; a board and a
    /// stack on the second; and a third page nothing aims at, holding what a rewrite
    /// would most easily lose.
    private static let json = #"""
    {"version":"2.26","variables":{"brand":{"type":"color","value":"#112233"},"spare":{"type":"number","value":1}},"children":[
     {"type":"page","id":"pgOne","name":"Home","children":[
      {"type":"frame","id":"brd01","name":"Board","x":0,"y":0,"width":400,"height":300,"layout":"none","children":[
       {"type":"text","id":"ttl01","name":"Title","content":"Hi","fill":"#000000"}]},
      {"type":"ref","id":"ins01","name":"Badged","ref":"cmp01","x":500,"y":0}]},
     {"type":"page","id":"pgTwo","name":"Parts","children":[
      {"type":"frame","id":"cmp01","name":"Badge","reusable":true,"x":0,"y":0,"width":80,"height":40,"layout":"none","children":[
       {"type":"text","id":"lbl01","name":"Label","content":"Go","fill":"#000000"}]},
      {"type":"frame","id":"far01","name":"Far","x":200,"y":0,"width":300,"height":200,"layout":"none","children":[
       {"type":"rectangle","id":"r0002","name":"A","x":10,"y":10,"width":20,"height":20},
       {"type":"rectangle","id":"r0003","name":"B","x":100,"y":100,"width":20,"height":20}]},
      {"type":"frame","id":"end01","name":"End","x":600,"y":0,"width":50,"height":50},
      {"type":"frame","id":"stk01","name":"Stack","x":900,"y":0,"width":200,"height":50,"children":[
       {"type":"rectangle","id":"r0004","name":"C","width":20,"height":20},
       {"type":"rectangle","id":"r0005","name":"D","width":20,"height":20}]},
      {"type":"connection","id":"con01","source":{"path":"r0002","anchor":"right"},"target":{"path":"r0003","anchor":"left"}}]},
     {"type":"page","id":"pgThr","name":"Quiet","metadata":{"type":"someone","k":1},"zzz":[1,2],"children":[
      {"type":"frame","id":"qfr01","name":"Hollow","x":0,"y":0,"width":10,"height":10,"children":[]},
      {"type":"ref","id":"qin01","name":"Quoted","ref":"cmp01","x":100,"y":0},
      {"type":"connection","id":"qcn01","source":{"path":"qfr01","anchor":"right"},"target":{"path":"qin01","anchor":"left"}}]}]}
    """#

    private static let pageIDs = ["pgOne", "pgTwo", "pgThr"]

    /// One write: the commands that make it, and the pages it may change.
    struct Write: CustomTestStringConvertible {
        var testDescription: String
        /// Commands run first, whose result the comparison starts from.
        var setup: [[String]] = []
        var command: [String]
        var stdin: String?
        var changes: Set<String>
    }

    private static func write(
        _ name: String, _ command: [String], changes: Set<String>, setup: [[String]] = [], stdin: String? = nil
    ) -> Write {
        Write(testDescription: name, setup: setup, command: command, stdin: stdin, changes: changes)
    }

    private static let newFrame = #"{"type":"frame","id":"new01","name":"New","width":10,"height":10}"#

    /// A replacement keeps its target's id, so it writes none.
    private static let replacement = #"{"type":"frame","name":"New","width":10,"height":10}"#

    static let writes: [Write] = [
        write("add to the document", ["add", "FILE", "document", "-F", "-"], changes: ["pgOne"], stdin: newFrame),
        write("add to a page", ["add", "FILE", "Parts", "-F", "-"], changes: ["pgTwo"], stdin: newFrame),
        write("add into a later board", ["add", "FILE", "far01", "-F", "-"], changes: ["pgTwo"], stdin: newFrame),
        write("set", ["set", "FILE", "Parts/Far", "common.name=Farther"], changes: ["pgTwo"]),
        write("set in a component", ["set", "FILE", "lbl01", "kind.content=Stop"], changes: ["pgTwo"]),
        write("override", ["override", "FILE", "ins01/lbl01", "kind.content=Mine"], changes: ["pgOne"]),
        write("mv within a page", ["mv", "FILE", "Parts/End", "Parts/Far"], changes: ["pgTwo"]),
        write("mv a board to the first page", ["mv", "FILE", "end01", "Home"], changes: ["pgOne", "pgTwo"]),
        write("mv a board and its connector", ["mv", "FILE", "far01", "Quiet"], changes: ["pgTwo", "pgThr"]),
        write("cp to the document", ["cp", "FILE", "Parts/Far", "document"], changes: ["pgOne"]),
        write("cp within a later stack", ["cp", "FILE", "r0004", "stk01"], changes: ["pgTwo"]),
        write("rm a later board", ["rm", "FILE", "Parts/End"], changes: ["pgTwo"]),
        write("rm a board with a connector", ["rm", "FILE", "far01"], changes: ["pgTwo"]),
        write("rm a component, detaching", ["rm", "FILE", "cmp01", "--detach"], changes: ["pgOne", "pgTwo", "pgThr"]),
        write(
            "replace a later board", ["replace", "FILE", "Parts/End", "-F", "-"], changes: ["pgTwo"],
            stdin: replacement
        ),
        write("group in a later board", ["group", "FILE", "r0002", "r0003", "--frame"], changes: ["pgTwo"]),
        write("group later boards", ["group", "FILE", "Parts/End", "Parts/Stack"], changes: ["pgTwo"]),
        write("ungroup a later board", ["ungroup", "FILE", "far01"], changes: ["pgTwo"]),
        write("scale", ["scale", "FILE", "far01", "--by", "2"], changes: ["pgTwo"]),
        write(
            "apply", ["apply", "FILE", "-F", "-", "--atomic"], changes: ["pgOne", "pgTwo"],
            stdin: """
            {"op":"add","parent":"document","node":{"type":"frame","id":"new01","name":"New"}}
            {"op":"set","target":"Parts/Far","props":{"common.name":"Farther"}}
            """
        ),
        write(
            "js", ["js", "FILE", "-F", "-"], changes: ["pgTwo"],
            stdin: #"doc.set("Parts/Far", {"common.name": "Farther"}); doc.add("Parts", {type: "frame", name: "New"});"#
        ),
        write("paste to the document", ["paste", "FILE", "CLIP"], changes: ["pgOne"]),
        write("paste into a later board", ["paste", "FILE", "CLIP", "--into", "Parts/Far"], changes: ["pgTwo"]),
        write("paste onto a page", ["paste", "FILE", "CLIP", "--into", "Parts"], changes: ["pgTwo"]),
        write("paste after a later board", ["paste", "FILE", "CLIP", "--after", "Parts/End"], changes: ["pgTwo"]),
        write("comment on a later node", ["comment", "FILE", "Parts/Far", "Why?"], changes: ["pgTwo"]),
        write("comment on the canvas", ["comment", "FILE", "--at", "5,5", "Here"], changes: ["pgOne"]),
        write(
            "reply", ["reply", "FILE", "cmt01", "Because."], changes: ["pgTwo"],
            setup: [["comment", "FILE", "Parts/Far", "Why?", "--id", "cmt01"]]
        ),
        write(
            "resolve", ["resolve", "FILE", "cmt01"], changes: ["pgTwo"],
            setup: [["comment", "FILE", "Parts/Far", "Why?", "--id", "cmt01"]]
        ),
        write("vars set", ["vars", "set", "FILE", "brand=#445566"], changes: []),
        write("vars rm", ["vars", "rm", "FILE", "spare"], changes: []),
        write("vars axis add", ["vars", "axis", "add", "FILE", "mode=light,dark"], changes: []),
        write("imports set", ["imports", "set", "FILE", "K", "LIBRARY"], changes: []),
        write(
            "imports rm", ["imports", "rm", "FILE", "K"], changes: [],
            setup: [["imports", "set", "FILE", "K", "LIBRARY"]]
        ),
    ]

    private struct Scratch {
        let fixture: CommandFixture
        let file: URL
        let clip: URL
        let library: URL

        init() throws {
            fixture = try CommandFixture(fixture: "batch.pen")
            file = fixture.root.appendingPathComponent("pages.pen")
            try PenParser.encodeCanonical(PenParser.parse(MultiPageWriteTests.json)).write(to: file)
            library = fixture.root.appendingPathComponent("library.pen")
            try Data(#"{"version":"2.26","children":[]}"#.utf8).write(to: library)
            clip = fixture.root.appendingPathComponent("clip.json")
            let copied = try fixture.run(["clip", file.path, "far01", "--json"])
            try Data(copied.stdout.utf8).write(to: clip)
        }

        func run(_ command: [String], stdin: String? = nil) throws -> CommandRun {
            let names = ["FILE": file.path, "CLIP": clip.path, "LIBRARY": library.lastPathComponent]
            let writer = command.first == "undo" || command.first == "migrate" ? [] : ["--as", "ana"]
            return try fixture.run(command.map { names[$0] ?? $0 } + writer, stdin: stdin.map { Data($0.utf8) })
        }

        func document() throws -> PenDocument {
            try PenParser.parse(Data(contentsOf: file))
        }
    }

    /// Each page on its own, as the file writes it.
    private static func pages(of document: PenDocument) throws -> [String: Data] {
        try Dictionary(uniqueKeysWithValues: document.pages.map { page in
            try (page.id, PenParser.encodeCanonical(PenDocument(version: document.version, pages: [page])))
        })
    }

    @Test("Each write verb changes the pages it names and no other", arguments: writes)
    func untouchedPages(_ write: Write) throws {
        let scratch = try Scratch()
        for command in write.setup {
            let run = try scratch.run(command)
            #expect(run.status == 0, "\(run.stderr)")
        }
        let before = try Self.pages(of: scratch.document())

        let run = try scratch.run(write.command, stdin: write.stdin)

        #expect(run.status == 0, "\(run.stderr)")
        let document = try scratch.document()
        let after = try Self.pages(of: document)
        #expect(document.pages.map(\.id) == Self.pageIDs)
        for id in Self.pageIDs {
            #expect((after[id] != before[id]) == write.changes.contains(id), "\(id)")
        }
    }

    @Test("A dry run writes nothing")
    func dryRun() throws {
        let scratch = try Scratch()
        let before = try Data(contentsOf: scratch.file)
        let run = try scratch.run(["rm", "FILE", "far01", "--dry-run"])
        #expect(run.status == 0, "\(run.stderr)")
        #expect(try Data(contentsOf: scratch.file) == before)
    }

    @Test("Undo puts every page back, byte for byte", arguments: writes)
    func undo(_ write: Write) throws {
        let scratch = try Scratch()
        for command in write.setup {
            _ = try scratch.run(command)
        }
        let before = try Data(contentsOf: scratch.file)
        #expect(try scratch.run(write.command, stdin: write.stdin).status == 0)

        let run = try scratch.run(["undo", "FILE", "--as", "ana"])

        #expect(run.status == 0, "\(run.stderr)")
        #expect(try Data(contentsOf: scratch.file) == before)
    }

    @Test("A board replaced on a later page stays on it, where it was")
    func replacedInPlace() throws {
        let scratch = try Scratch()
        #expect(try scratch.run(["replace", "FILE", "Parts/End", "-F", "-"], stdin: Self.replacement).status == 0)
        #expect(try scratch.document().pages[1].children.map(\.common.name) == ["Badge", "Far", "New", "Stack", nil])
    }

    @Test("Instances detached by a delete stay on their pages, their connectors with them")
    func detachedInPlace() throws {
        let scratch = try Scratch()
        #expect(try scratch.run(["rm", "FILE", "cmp01", "--detach"]).status == 0)
        let pages = try scratch.document().pages
        #expect(pages[0].children.map(\.common.name) == ["Board", "Badged"])
        #expect(pages[2].children.map(\.common.name) == ["Hollow", "Quoted", nil])
        guard case let .connection(data) = pages[2].children[2].kind else {
            Issue.record("no connector")
            return
        }
        #expect(data.target.path == pages[2].children[1].id)
    }

    @Test("Copies and their connectors land on one page")
    func copiedConnectors() throws {
        let scratch = try Scratch()
        #expect(try scratch.run(["cp", "FILE", "Parts/Far", "document"]).status == 0)
        let first = try scratch.document().pages[0].children
        #expect(first.count == 4)
        #expect(try scratch.run(["paste", "FILE", "CLIP", "--into", "Quiet"]).status == 0)
        #expect(try scratch.document().pages[2].children.count == 5)
    }

    @Test("An add to a later page prints the path that names the page")
    func addedPath() throws {
        let scratch = try Scratch()
        let run = try scratch.run(["add", "FILE", "Parts", "-F", "-", "--json"], stdin: Self.newFrame)
        let report = run.stdout.replacingOccurrences(of: "\\/", with: "/")
        #expect(report.contains(#""path" : "Parts/New""#), "\(run.stdout)")
    }

    @Test("Migrating old-style metadata on a later page rewrites that page alone")
    func migrate() throws {
        let scratch = try Scratch()
        let old = Self.json.replacingOccurrences(
            of: #""name":"End","#, with: #""name":"End","metadata":{"type":"woodcase","_role":"button"},"#
        )
        try PenParser.encodeCanonical(PenParser.parse(old)).write(to: scratch.file)
        let before = try Self.pages(of: scratch.document())

        let run = try scratch.run(["migrate", "FILE", "--as", "ana"])

        #expect(run.status == 0, "\(run.stderr)")
        let after = try Self.pages(of: scratch.document())
        #expect(after["pgOne"] == before["pgOne"])
        #expect(after["pgTwo"] != before["pgTwo"])
        #expect(after["pgThr"] == before["pgThr"])
    }
}
