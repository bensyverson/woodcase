//
//  PageBatchTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// The batch grammar's page lines, and a node delete that moves components.
@MainActor
struct PageBatchTests {
    private let document: EditableDocument

    init() throws {
        document = try PageVerbFixture.document()
    }

    private func operations(_ jsonl: String) throws -> [BatchOperation] {
        try BatchOperation.decodeJSONL(jsonl)
    }

    private func run(_ jsonl: String) throws -> BatchReport {
        try BatchApplier.apply(operations(jsonl), to: document)
    }

    private func failure(_ line: String) throws -> String? {
        try run(line).lines.first?.error
    }

    @Test("Every page line reads back as it was written")
    func roundTrip() throws {
        let lines = #"""
        {"op":"pageAdd","name":"Extras","at":1,"tag":"extras","rev":"aa"}
        {"op":"pageRename","page":"Parts","name":"Library"}
        {"op":"pageMv","page":"pgTwo","at":0}
        {"op":"pageRm","page":"Parts","moveComponents":true}
        {"op":"pageRm","page":"Parts","detach":true}
        {"op":"rm","target":"Parts/Library","moveComponents":true}
        """#
        let parsed = try operations(lines)
        let encoded = try parsed.map { try String(decoding: JSONEncoder().encode($0), as: UTF8.self) }
        #expect(try operations(encoded.joined(separator: "\n")) == parsed)
        guard case let .pageRm(op) = parsed[3] else {
            Issue.record("not a page delete")
            return
        }
        #expect(op.components == .move)
    }

    @Test("Asking both to detach and to move is refused", arguments: ["pageRm", "rm"])
    func bothChoices(op: String) {
        #expect(throws: (any Error).self) {
            try operations(#"{"op":"\#(op)","page":"Parts","target":"Parts","detach":true,"moveComponents":true}"#)
        }
    }

    @Test("A page is added, filled by its tag, renamed, reordered")
    func pageLifecycle() throws {
        let report = try run(#"""
        {"op":"pageAdd","name":"Extras","tag":"extras"}
        {"op":"mv","target":"Home/Board","parent":"@extras"}
        {"op":"pageRename","page":"@extras","name":"Spare"}
        {"op":"pageMv","page":"Spare","at":0}
        """#)
        #expect(report.lines.map(\.status) == [.applied, .applied, .applied, .applied])
        #expect(document.pages.map(\.name) == ["Spare", "Home", "Parts"])
        #expect(document.rootIDs(onPage: document.firstPageID) == ["brd01"])
        #expect(report.lines.first?.created.first?.name == "Extras")
    }

    @Test("A failed page add cascades to the lines that use its tag")
    func cascade() throws {
        let report = try run(#"""
        {"op":"pageAdd","name":" ","tag":"extras"}
        {"op":"mv","target":"Home/Board","parent":"@extras"}
        """#)
        #expect(report.lines.map(\.status) == [.failed, .cascaded])
    }

    @Test("A page revision guards a rename")
    func guarded() throws {
        let stale = try failure(#"{"op":"pageRename","page":"Parts","name":"A","rev":"0000000000000000"}"#)
        #expect(stale != nil)
        let rev = try #require(document.revision(of: "pgTwo"))
        #expect(try failure(#"{"op":"pageRename","page":"Parts","name":"A","rev":"\#(rev)"}"#) == nil)
    }

    @Test("A page delete refuses, naming the choices, then moves the components when told to")
    func removePage() throws {
        let refused = try #require(try failure(#"{"op":"pageRm","page":"Parts"}"#))
        #expect(refused.contains("detach") && refused.contains("moveComponents"))
        let result = try #require(try run(#"{"op":"pageRm","page":"Parts","moveComponents":true}"#).lines.first)
        #expect(result.status == .applied)
        #expect(result.divergences.contains { $0.kind == .movedComponents })
        #expect(document.pages.map(\.id) == ["pgOne"])
        #expect(document.pageID(containing: "cmp01") == "pgOne")
    }

    @Test("A detaching page delete says what it detached, by the page's name")
    func removePageDetaching() throws {
        let result = try #require(try run(#"{"op":"pageRm","page":"Parts","detach":true}"#).lines.first)
        #expect(result.status == .applied)
        let note = result.divergences.first { $0.kind == .detachedInstances }
        #expect(note?.target == "Parts")
        #expect(note?.note.contains("Go") == true)
    }

    @Test("A node delete moves the components it holds when told to")
    func removeNodeMoving() throws {
        let result = try #require(try run(#"{"op":"rm","target":"Parts/Library","moveComponents":true}"#).lines.first)
        #expect(result.status == .applied)
        #expect(result.divergences.contains { $0.kind == .movedComponents })
        #expect(document.node(id: "lib01") == nil)
        #expect(document.pageID(containing: "chp01") == "pgOne")
    }

    @Test("A detaching delete of a board detaches the instances of what it holds")
    func removeNodeDetaching() throws {
        let result = try #require(try run(#"{"op":"rm","target":"Parts/Library","detach":true}"#).lines.first)
        #expect(result.status == .applied)
        #expect(result.divergences.contains { $0.kind == .detachedInstances })
    }

    @Test("Nodes lifted onto a page by a batch move are placed apart")
    func moveNested() throws {
        let report = try run(#"""
        {"op":"pageAdd","name":"Empty"}
        {"op":"mv","target":"chp01","parent":"Empty"}
        {"op":"mv","target":"loc01","parent":"Empty"}
        """#)
        #expect(report.lines.allSatisfy { $0.status == .applied })
        #expect(RootOverlap.overlaps(in: document).isEmpty)
    }

    @Test("A page line's inverse takes it back")
    func inverse() throws {
        let before = document.documentRevision
        let results = try run(#"""
        {"op":"pageAdd","name":"Extras"}
        {"op":"pageRename","page":"Parts","name":"Library"}
        {"op":"pageMv","page":"Library","at":0}
        {"op":"pageRm","page":"Library","moveComponents":true}
        """#).lines
        #expect(results.allSatisfy { $0.status == .applied })
        for result in results.reversed() {
            for operation in result.inverse {
                try document.apply(operation)
            }
        }
        #expect(document.documentRevision == before)
    }
}
