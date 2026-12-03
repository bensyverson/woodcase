//
//  PageAddressClashTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Addresses that name both a page and a node, and the connectors a move to another page
/// takes along or leaves joining two.
@MainActor
struct PageAddressClashTests {
    @Test("On several pages, a first-page node named like a page's id is not silently the page")
    func nodeNamedLikeAPageID() throws {
        let document = try PageAddressFixture.document(pages: #"""
        {"type":"page","id":"page","name":"Home","children":[
         {"type":"frame","id":"cmp01","name":"Cmp","reusable":true,"x":0,"y":0,"width":9,"height":9,"layout":"none","children":[
          {"type":"text","id":"lbl01","name":"Label","content":"c"}]},
         {"type":"ref","id":"ins01","name":"page","ref":"cmp01","x":50,"y":0}]},
        {"type":"page","id":"pgTwo","name":"Parts","children":[]}
        """#)
        #expect((try? document.resolve("page/Label")) != .node(id: "lbl01"))
    }

    @Test("Every candidate of a page and node clash resolves")
    func clashCandidates() throws {
        let document = try PageAddressFixture.document(pages: #"""
        {"type":"page","id":"pgOne","name":"Home","children":[
         {"type":"frame","id":"prt01","name":"Parts","width":10,"height":10,"layout":"none","children":[
          {"type":"rectangle","id":"r0001","name":"Dot","width":1,"height":1}]}]},
        {"type":"page","id":"pgTwo","name":"Parts","children":[]}
        """#)
        let error = #expect(throws: EditingError.self) { try document.resolve("Parts/Dot") }
        for candidate in error?.candidates ?? [] {
            #expect((try? document.resolve(candidate.id)) != nil, "\(candidate.id)")
        }
    }

    private static let joined = #"""
    {"type":"page","id":"pgOne","name":"Home","children":[
     {"type":"frame","id":"one01","name":"One","x":0,"y":0,"width":100,"height":100},
     {"type":"connection","id":"con01","source":{"path":"one01","anchor":"right"},"target":{"path":"far01","anchor":"left"}}]},
    {"type":"page","id":"pgTwo","name":"Parts","children":[
     {"type":"frame","id":"far01","name":"Far","x":2000,"y":0,"width":100,"height":100}]}
    """#

    @Test("A planned move into a frame of another page takes the connectors along")
    func plannedMove() throws {
        let document = try PageAddressFixture.document(pages: Self.joined)
        let layout = PenLayoutState(document: PenVariableResolver.resolve(document.expandedDocument().0))
        let operations = try EditPlanner.planMove(
            nodeID: "one01", into: "far01", at: nil, keepingDrawnPlace: nil, snapping: .none, in: document, layout: layout
        )
        for operation in operations {
            try document.apply(operation)
        }
        #expect(document.pageID(containing: "con01") == "pgTwo")
    }

    @Test("Moving a connector alone off its ends' page says so")
    func loneConnector() throws {
        let document = try PageAddressFixture.document(pages: Self.joined)
        let line = #"{"op":"mv","target":"con01","parent":"Parts"}"#
        let result = try BatchApplier.applyOne(JSONDecoder().decode(BatchOperation.self, from: Data(line.utf8)), to: document)
        #expect(result.divergences.contains { $0.kind == .splitConnectors })
    }

    @Test("An add naming both a page's id and a first-page frame is refused, not written as a board")
    func addParentClash() throws {
        let document = try PageAddressFixture.document(pages: #"""
        {"type":"page","id":"page","name":"Home","children":[
         {"type":"frame","id":"frm01","name":"page","x":0,"y":0,"width":100,"height":100}]},
        {"type":"page","id":"pgTwo","name":"Parts","children":[]}
        """#)
        let line = #"{"op":"add","parent":"page","node":{"type":"frame","id":"new01","name":"New"}}"#
        let operation = try JSONDecoder().decode(BatchOperation.self, from: Data(line.utf8))
        #expect(throws: (any Error).self) { try BatchApplier.applyOne(operation, to: document) }
        #expect(document.node(id: "new01") == nil)
    }

    @Test("A page and node clash that neither side can follow is not found, with no dead candidates")
    func clashLeadingNowhere() throws {
        let document = try PageAddressFixture.document(pages: #"""
        {"type":"page","id":"pgOne","name":"Home","children":[
         {"type":"frame","id":"prt01","name":"Parts","width":10,"height":10,"layout":"none","children":[]}]},
        {"type":"page","id":"pgTwo","name":"Parts","children":[]}
        """#)
        let error = #expect(throws: EditingError.self) { try document.resolve("Parts/Zzz") }
        guard case .addressNotFound? = error else {
            Issue.record("\(String(describing: error))")
            return
        }
    }

    @Test("A planned move of both ends of a connector takes it along")
    func plannedRun() throws {
        let document = try PageAddressFixture.document(pages: #"""
        {"type":"page","id":"pgOne","name":"Home","children":[
         {"type":"frame","id":"one01","name":"One","x":0,"y":0,"width":100,"height":100},
         {"type":"frame","id":"two01","name":"Two","x":500,"y":0,"width":100,"height":100},
         {"type":"connection","id":"con01","source":{"path":"one01","anchor":"right"},"target":{"path":"two01","anchor":"left"}}]},
        {"type":"page","id":"pgTwo","name":"Parts","children":[
         {"type":"frame","id":"far01","name":"Far","x":2000,"y":0,"width":100,"height":100,"layout":"none","children":[]}]}
        """#)
        let layout = PenLayoutState(document: PenVariableResolver.resolve(document.expandedDocument().0))
        let plan = try EditPlanner.planMove(nodeIDs: ["one01", "two01"], into: "far01", in: document, layout: layout)
        for operation in plan.operations {
            try document.apply(operation)
        }
        #expect(document.pageID(containing: "con01") == "pgTwo")
    }

    @Test("A move of slot content and a board together takes the board's connectors along")
    func plannedSlotRun() throws {
        let document = try PageAddressFixture.document(pages: #"""
        {"type":"page","id":"pgOne","name":"Home","children":[
         {"type":"frame","id":"cmp01","name":"List","reusable":true,"x":0,"y":200,"width":100,"height":100,"children":[
          {"type":"frame","id":"slt01","name":"Items","slot":[],"width":50,"height":50}]},
         {"type":"ref","id":"ins01","name":"Filled","ref":"cmp01","x":200,"y":200,"descendants":{
          "slt01":{"children":[{"type":"rectangle","id":"cnt01","name":"Item","width":5,"height":5}]}}},
         {"type":"frame","id":"one01","name":"One","x":0,"y":0,"width":100,"height":100},
         {"type":"frame","id":"two01","name":"Two","x":500,"y":0,"width":100,"height":100},
         {"type":"connection","id":"con01","source":{"path":"one01","anchor":"right"},"target":{"path":"far01","anchor":"left"}}]},
        {"type":"page","id":"pgTwo","name":"Parts","children":[
         {"type":"frame","id":"far01","name":"Far","x":2000,"y":0,"width":100,"height":100,"layout":"none","children":[]}]}
        """#)
        let layout = PenLayoutState(document: PenVariableResolver.resolve(document.expandedDocument().0))
        let plan = try EditPlanner.planMove(nodeIDs: ["ins01/cnt01", "one01"], into: "far01", in: document, layout: layout)
        for operation in plan.operations {
            try document.apply(operation)
        }
        #expect(document.pageID(containing: "one01") == "pgTwo")
        #expect(document.pageID(containing: "con01") == "pgTwo")
    }

    @Test("A connector moved inside one of its ends' frames away from the other says so")
    func nestedConnectorSplit() throws {
        let document = try PageAddressFixture.document(pages: #"""
        {"type":"page","id":"pgOne","name":"Home","children":[
         {"type":"frame","id":"one01","name":"One","x":0,"y":0,"width":100,"height":100,"layout":"none","children":[
          {"type":"rectangle","id":"r0001","name":"Dot","width":1,"height":1},
          {"type":"connection","id":"con01","source":{"path":"r0001","anchor":"right"},"target":{"path":"two01","anchor":"left"}}]},
         {"type":"frame","id":"two01","name":"Two","x":500,"y":0,"width":100,"height":100}]},
        {"type":"page","id":"pgTwo","name":"Parts","children":[]}
        """#)
        let line = #"{"op":"mv","target":"one01","parent":"Parts"}"#
        let result = try BatchApplier.applyOne(JSONDecoder().decode(BatchOperation.self, from: Data(line.utf8)), to: document)
        #expect(result.divergences.contains { $0.kind == .splitConnectors })
    }
}
