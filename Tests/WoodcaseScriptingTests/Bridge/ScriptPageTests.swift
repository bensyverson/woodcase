//
//  ScriptPageTests.swift
//  WoodcaseScriptingTests
//

import Foundation
import Testing
import Woodcase
@testable import WoodcaseScripting

/// The page members of `doc`, and the page option of its reads.
@Suite("doc pages")
struct ScriptPageTests {
    private static let json = #"""
    {"version":"2.26","children":[
     {"type":"page","id":"pgOne","name":"Home","children":[
      {"type":"frame","id":"brd01","name":"Board","x":0,"y":0,"width":100,"height":100},
      {"type":"ref","id":"ins01","name":"Badged","ref":"cmp01","x":500,"y":0}]},
     {"type":"page","id":"pgTwo","name":"Parts","children":[
      {"type":"frame","id":"cmp01","name":"Badge","reusable":true,"x":0,"y":0,"width":80,"height":40},
      {"type":"text","id":"ttl01","name":"Bare","content":"x"}]}]}
    """#

    private func document() throws -> EditableDocument {
        try EditableDocument(from: PenParser.parse(Self.json))
    }

    /// The result of a script that must succeed, as a string list.
    private func strings(_ body: String, over document: EditableDocument) throws -> [String] {
        let run = ScriptHost.run([.text(body, name: "<argv>")], over: document)
        #expect(run.error == nil, "the script failed: \(run.error?.message ?? "")")
        guard case let .array(values) = try #require(run.result) else {
            Issue.record("expected an array, got \(String(describing: run.result))")
            return []
        }
        return values.map { value in
            guard case let .string(text) = value else { return "\(value)" }
            return text
        }
    }

    private func code(_ body: String, over document: EditableDocument) -> String? {
        ScriptHost.run([.text(body, name: "<argv>")], over: document).error?.code
    }

    @Test("doc.tree and doc.lint take one page")
    func pageReads() throws {
        let document = try document()
        #expect(try strings("doc.tree(null, {page: 'Parts', depth: 0}).map(r => r.id)", over: document) == ["cmp01", "ttl01"])
        #expect(try strings("doc.lint(null, {page: 'Home'}).filter(f => f.nodeID === 'ttl01').map(f => f.check)", over: document) == [])
        #expect(try strings("doc.lint(null, {page: 'pgTwo'}).filter(f => f.nodeID === 'ttl01').map(f => f.check)", over: document)
            .contains("text-without-fill"))
        #expect(code("doc.tree(null, {page: 'Nope'})", over: document) == "pageNotNamed")
    }

    @Test("doc.pages lists, adds, renames, reorders and deletes pages")
    func pageWrites() throws {
        let document = try document()
        let names = try strings(#"""
        const added = doc.pages.add('Extras');
        doc.pages.rename(added.id, 'Spare');
        doc.pages.mv('Spare', 0);
        doc.mv('Home/Board', 'Spare');
        doc.pages.rm('Parts', {moveComponents: true});
        doc.pages.list().map(p => p.name + ':' + p.boards)
        """#, over: document)
        // The used component goes to the first page left, which is Spare by then.
        #expect(names == ["Spare:2", "Home:1"])
        #expect(document.pageID(containing: "cmp01") == document.firstPageID)
    }

    @Test("doc.rm moves components when told to, and both choices are refused")
    func removals() throws {
        let document = try document()
        #expect(code("doc.pages.rm('Parts')", over: document) == "componentHasInstances")
        #expect(code("doc.pages.rm('Parts', {detach: true, moveComponents: true})", over: document) == "badArgument")
        _ = try strings("doc.rm('Parts/Badge', {moveComponents: true}); []", over: document)
        #expect(document.pageID(containing: "cmp01") == "pgOne")
    }

    @Test("A blank page name is refused")
    func blank() throws {
        #expect(try code("doc.pages.add(' ')", over: document()) == "documentRefused")
    }
}
