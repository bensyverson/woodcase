//
//  PageWritePathTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Writes to a document of several pages that join connectors across pages, count an
/// index on the canvas, or name a page and a node alike.
@MainActor
struct PageWritePathTests {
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

    private func isSplit(_ result: BatchLineResult) -> Bool {
        result.divergences.contains { $0.kind == .splitConnectors }
    }

    @Test("A copy of a lone connector to another page is written and reported")
    func copyConnector() throws {
        let result = try run(#"{"op":"cp","source":"con01","parent":"Home"}"#)
        #expect(isSplit(result))
        #expect(document.rootIDs(onPage: "pgOne").count == 2)
    }

    @Test("A copy of a lone connector on its own page is not reported")
    func copyConnectorInPlace() throws {
        #expect(try !isSplit(run(#"{"op":"cp","source":"con01","parent":"Parts"}"#)))
    }

    @Test("An added connector whose ends are on another page is written and reported")
    func addConnector() throws {
        let result = try run(#"""
        {"op":"add","parent":"document","node":{"type":"connection","id":"con09","name":"C","source":{"path":"r0002","anchor":"right"},"target":{"path":"r0003","anchor":"left"}}}
        """#)
        #expect(isSplit(result))
        #expect(result.divergences.contains { $0.target.contains("con09") })
    }

    @Test("An added connector on the page of its ends is not reported")
    func addConnectorInPlace() throws {
        #expect(try !isSplit(run(#"""
        {"op":"add","parent":"Parts","node":{"type":"connection","id":"con09","name":"C","source":{"path":"r0002","anchor":"right"},"target":{"path":"r0003","anchor":"left"}}}
        """#)))
    }

    @Test("A connector end set to a node of another page is written and reported")
    func setConnectorEnd() throws {
        let result = try run(#"{"op":"set","target":"con01","props":{"kind.target":{"path":"brd02","anchor":"left"}}}"#)
        #expect(isSplit(result))
    }

    @Test("Setting anything else on a connector that already joins two pages is not reported again")
    func setSplitConnectorName() throws {
        _ = try run(#"{"op":"set","target":"con01","props":{"kind.target":{"path":"brd02","anchor":"left"}}}"#)
        #expect(try !isSplit(run(#"{"op":"set","target":"con01","props":{"common.name":"Wire"}}"#)))
    }

    @Test("A replace that writes a connector joining two pages is reported")
    func replaceConnector() throws {
        let result = try run(#"""
        {"op":"replace","target":"con01","node":{"type":"connection","name":"C","source":{"path":"r0002","anchor":"right"},"target":{"path":"brd02","anchor":"left"}}}
        """#)
        #expect(isSplit(result))
    }

    @Test("Lint names a connector joining two pages, and only that one")
    func lintSplitConnector() throws {
        #expect(try !DocumentLinter.findings(in: document).contains { $0.check == .connectionAcrossPages })
        _ = try run(#"{"op":"set","target":"con01","props":{"kind.target":{"path":"brd02","anchor":"left"}}}"#)
        let found = try DocumentLinter.findings(in: document).filter { $0.check == .connectionAcrossPages }
        #expect(found.map(\.nodeID) == ["con01"])
        #expect(found.first?.message.contains("Home") == true)
        #expect(found.first?.message.contains("Parts") == true)
    }

    @Test("Lint names a connector whose two ends are both on another page")
    func lintStrayConnector() throws {
        _ = try run(#"{"op":"cp","source":"con01","parent":"Home"}"#)
        let found = try DocumentLinter.findings(in: document).filter { $0.check == .connectionAcrossPages }
        #expect(found.count == 1)
    }

    private func move(_ ids: [String], at index: Int) throws {
        let plan = try EditPlanner.planMove(nodeIDs: ids, into: nil, at: index, in: document, layout: layout())
        for operation in plan.operations {
            try document.apply(operation)
        }
    }

    @Test("Slot content moved onto the canvas of a later page takes an index of that page")
    func slotContentIndex() throws {
        let count = document.rootIDs(onPage: "pgTwo").count
        try move(["ins01/cnt01"], at: count)
        #expect(document.rootIDs(onPage: "pgTwo").last == "cnt01")
    }

    @Test("A run of roots from two pages moved to the canvas at an index lands there on each")
    func mixedRun() throws {
        try move(["brd02", "end01"], at: 0)
        #expect(document.rootIDs(onPage: "pgOne") == ["brd02"])
        #expect(document.rootIDs(onPage: "pgTwo").first == "end01")
    }

    @Test("A run keeps its order on each page it lands on")
    func mixedRunOrder() throws {
        try move(["end01", "brd02", "cmp01"], at: 0)
        #expect(document.rootIDs(onPage: "pgTwo").prefix(2) == ["end01", "cmp01"])
    }

    @Test("An index past one page's boards is refused for a run spanning pages")
    func mixedRunPastEnd() {
        #expect(throws: EditRefusal.self) {
            try EditPlanner.planMove(nodeIDs: ["end01", "brd02"], into: nil, at: 1, in: document, layout: layout())
        }
    }

    @Test("A page and node path that reaches one node either way resolves to it")
    func sameTarget() throws {
        let document = try Self.pageNamedFrame()
        #expect(try document.resolve("page/Title") == .node(id: "ttl01"))
    }

    @Test("A page and node path only one reading follows stays ambiguous")
    func oneSidedTarget() throws {
        let document = try Self.pageNamedFrame()
        #expect {
            try document.resolve("page/page")
        } throws: { error in
            guard case .ambiguousAddress = error as? EditingError else { return false }
            return true
        }
    }

    private static func pageNamedFrame() throws -> EditableDocument {
        try PageAddressFixture.document(pages: #"""
        {"type":"page","id":"page","name":"Home","children":[
         {"type":"frame","id":"frm01","name":"page","x":0,"y":0,"width":100,"height":100,"layout":"none","children":[
          {"type":"text","id":"ttl01","name":"Title","content":"x"}]}]},
        {"type":"page","id":"pgTwo","name":"Parts","children":[]}
        """#)
    }
}
