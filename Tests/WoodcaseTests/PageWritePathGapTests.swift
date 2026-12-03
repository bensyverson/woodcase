//
//  PageWritePathGapTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Writes to a document of several pages that still go wrong, each test naming the issue
/// that tracks it.
@MainActor
struct PageWritePathGapTests {
    private static let pages = #"""
    {"type":"page","id":"pgOne","name":"Home","children":[
     {"type":"frame","id":"brd02","name":"Other","x":300,"y":0,"width":20,"height":20}]},
    {"type":"page","id":"pgTwo","name":"Parts","children":[
     {"type":"frame","id":"cmp01","name":"List","reusable":true,"x":0,"y":900,"width":100,"height":100,"children":[
      {"type":"frame","id":"slt01","name":"Items","slot":[],"width":50,"height":50}]},
     {"type":"frame","id":"far01","name":"Far","x":1000,"y":500,"width":300,"height":200,"layout":"none","children":[
      {"type":"rectangle","id":"r0002","name":"A","x":50,"y":50,"width":10,"height":10},
      {"type":"rectangle","id":"r0003","name":"B","x":100,"y":100,"width":10,"height":10}]},
     {"type":"ref","id":"ins01","name":"Filled","ref":"cmp01","x":200,"y":900,"descendants":{
      "slt01":{"children":[{"type":"rectangle","id":"cnt01","name":"Item","width":5,"height":5}]}}},
     {"type":"frame","id":"end01","name":"End","x":2000,"y":500,"width":100,"height":100},
     {"type":"connection","id":"con01","source":{"path":"r0002","anchor":"right"},"target":{"path":"r0003","anchor":"left"}}]}
    """#

    private let document: EditableDocument

    init() throws {
        document = try PageAddressFixture.document(pages: Self.pages)
    }

    private func run(_ line: String) throws -> BatchLineResult {
        try BatchApplier.applyOne(JSONDecoder().decode(BatchOperation.self, from: Data(line.utf8)), to: document)
    }

    private func layout() -> PenLayoutState {
        PenLayoutState(document: PenVariableResolver.resolve(document.expandedDocument().0))
    }

    @Test("A copy of a lone connector to another page is not silent", .disabled("DY6t92"))
    func copyConnector() {
        guard let result = try? run(#"{"op":"cp","source":"con01","parent":"Home"}"#) else { return }
        #expect(result.divergences.contains { $0.kind == .splitConnectors })
    }

    @Test("An added connector whose ends are on another page is not silent", .disabled("DY6t92"))
    func addConnector() {
        let line = #"""
        {"op":"add","parent":"document","node":{"type":"connection","id":"con09","name":"C","source":{"path":"r0002","anchor":"right"},"target":{"path":"r0003","anchor":"left"}}}
        """#
        guard let result = try? run(line) else { return }
        #expect(result.divergences.contains { $0.kind == .splitConnectors })
    }

    @Test("Slot content moved onto the canvas of a later page takes an index of that page", .disabled("Ucr85l"))
    func slotContentIndex() throws {
        let count = document.rootIDs(onPage: "pgTwo").count
        let plan = try EditPlanner.planMove(nodeIDs: ["ins01/cnt01"], into: nil, at: count, in: document, layout: layout())
        for operation in plan.operations {
            try document.apply(operation)
        }
        #expect(document.rootIDs(onPage: "pgTwo").last == "cnt01")
    }

    @Test("A run of roots from two pages moved to the canvas at an index lands there on each", .disabled("Ucr85l"))
    func mixedRun() throws {
        let plan = try EditPlanner.planMove(nodeIDs: ["brd02", "end01"], into: nil, at: 0, in: document, layout: layout())
        for operation in plan.operations {
            try document.apply(operation)
        }
        #expect(document.rootIDs(onPage: "pgTwo").first == "end01")
    }

    @Test("A page and node path that reaches one node either way resolves to it", .disabled("srYR9B"))
    func sameTarget() throws {
        let document = try PageAddressFixture.document(pages: #"""
        {"type":"page","id":"page","name":"Home","children":[
         {"type":"frame","id":"frm01","name":"page","x":0,"y":0,"width":100,"height":100,"layout":"none","children":[
          {"type":"text","id":"ttl01","name":"Title","content":"x"}]}]},
        {"type":"page","id":"pgTwo","name":"Parts","children":[]}
        """#)
        #expect(try document.resolve("page/Title") == .node(id: "ttl01"))
    }
}
