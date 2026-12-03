//
//  ScaleInstanceDashTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A scale of an instance writes each dash, dash offset and run size inside it as the
/// instance's own override, and a file write spells the dashes natively.
@MainActor
struct ScaleInstanceDashTests {
    private static let component = ##"""
    {"type":"frame","id":"Cmp01","name":"Card","reusable":true,"width":100,"height":100,
     "stroke":"#000000","strokeWidth":2,"strokeDash":[9,9],
     "children":[
      {"type":"rectangle","id":"Rec01","name":"Box","width":50,"height":20,"stroke":"#000000","strokeWidth":2,
       "metadata":{"type":"woodcase","woodcase":{"strokeDash":[4,2],"strokeDashOffset":1}}},
      {"type":"rectangle","id":"Rec02","name":"Native","width":50,"height":20,"stroke":"#000000","strokeWidth":2,"strokeDash":[3,3]},
      {"type":"text","id":"Txt01","name":"Words","content":"Hello",
       "metadata":{"type":"woodcase","woodcase":{"spans":{"text":"Hello","runs":[{"start":0,"end":5,"fontSize":10}]}}}}]}
    """##

    private func document(_ ref: String) throws -> EditableDocument {
        let file = #"{"version":"2.26","children":[{"type":"page","id":"page","name":"Page 1","children":[\#(Self.component),\#(ref)]}]}"#
        return try EditableDocument(from: PenParser.parse(Data(file.utf8)))
    }

    @Test("Scaling an instance scales the dashes and run sizes of its component, as overrides", arguments: [
        #"{"type":"ref","id":"Ref01","name":"Inst","ref":"Cmp01","x":200}"#,
        #"{"type":"ref","id":"Ref01","name":"Inst","ref":"Cmp01","x":200,"strokeDash":[6,3],"descendants":{"Rec02":{"strokeDash":[5,5]}}}"#,
    ])
    func instance(ref: String) throws {
        let document = try document(ref)
        let component = try PenParser.encodeToString(document.materialize())
        let native = ref.contains("strokeDash")
        try ScaleFixture.scale(["Ref01"], by: 2, in: document)

        let root = try document.expandRef(nodeID: "Ref01").expandedNode
        let children = root.kind.inlineChildren
        #expect(root.strokeDash?.lengths == (native ? [12, 6] : [18, 18]))
        #expect(children.first?.strokeDash == PenStrokeDash(lengths: [8, 4], phase: 2))
        #expect(children.dropFirst().first?.strokeDash?.lengths == (native ? [10, 10] : [6, 6]))
        #expect(children.last?.common.metadata?.textSpans?.runs.first?.fontSize == 20)
        #expect(try PenParser.encodeToString(document.materialize()) != component)
        let scaled = try #require(document.materialize().spellingStrokeDashes().firstPageChildren.last)
        guard case let .ref(data) = scaled.kind else {
            Issue.record("Ref01 is no longer an instance")
            return
        }
        // The file writes each scaled dash in the format's own key.
        #expect(data.rootOverrides?["strokeDash"] == (native ? [12, 6] : [18, 18]))
        #expect(data.descendants?["Rec02"]?.properties["strokeDash"] == (native ? [10, 10] : [6, 6]))
        #expect(scaled.common.metadata?[woodcase: .strokeDash] == nil)
    }

    @Test("Scaling an instance scales a shadow spread inside it", .disabled("Issue nUlcPc"))
    func shadowSpread() throws {
        let file = ##"""
        {"version":"2.26","children":[{"type":"page","id":"page","name":"Page 1","children":[
         {"type":"frame","id":"Cmp01","name":"C","reusable":true,"width":100,"height":100,"children":[
          {"type":"rectangle","id":"Rec01","name":"B","width":5,"height":5,
           "effect":{"type":"shadow","shadowType":"outer","offset":{"x":1,"y":1},"blur":2,"color":"#000000"},
           "metadata":{"type":"woodcase","woodcase":{"shadowSpread":[{"effect":0,"spread":2}]}}}]},
         {"type":"ref","id":"Ref01","name":"I","ref":"Cmp01","x":200}]}]}
        """##
        let document = try EditableDocument(from: PenParser.parse(Data(file.utf8)))
        try ScaleFixture.scale(["Ref01"], by: 2, in: document)
        let root = try document.expandRef(nodeID: "Ref01").expandedNode
        #expect(root.kind.inlineChildren.first?.shadowSpread(forEffect: 0) == 4)
    }

    @Test("Scaling a dashed node inside an instance overrides it")
    func inside() throws {
        let document = try document(#"{"type":"ref","id":"Ref01","name":"Inst","ref":"Cmp01","x":200}"#)
        try ScaleFixture.scale(["Ref01/Rec01"], by: 2, in: document)
        let root = try document.expandRef(nodeID: "Ref01").expandedNode
        #expect(root.kind.inlineChildren.first?.strokeDash == PenStrokeDash(lengths: [8, 4], phase: 2))
    }
}
