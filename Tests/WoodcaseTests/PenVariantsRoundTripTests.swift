//
//  PenVariantsRoundTripTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Format 2.25's component variants: a `variants` node, axis-map `reusable` and
/// `ref.variant` come back as written, and a ref to a set expands and takes overrides.
struct PenVariantsRoundTripTests {
    static let twoPages = Data(#"""
    {"version":"2.26","children":[
     {"type":"page","id":"pgOne","name":"Main","children":[
      {"type":"ref","id":"inst1","name":"Inst","ref":"set01","variant":{"size":"large"},"x":0,"y":100},
      {"type":"ref","id":"inst2","name":"InstDefault","ref":"set01","x":200,"y":100},
      {"type":"rectangle","id":"dashd","x":400,"y":0,"width":80,"height":80,"stroke":"#000000","strokeWidth":2,"strokeDash":[8,4]}]},
     {"type":"page","id":"pgTwo","name":"Components","children":[
      {"type":"variants","id":"set01","name":"Chip","gap":10,"reusable":{"size":["small","large"]},"children":[
       {"type":"frame","id":"vSmal","name":"Small","reusable":{"size":"small"},"width":40,"height":20},
       {"type":"frame","id":"vLarg","name":"Large","reusable":{"size":"large"},"width":120,"height":40}]}]}]}
    """#.utf8)

    private static let onePage = Data(#"""
    {"version":"2.26","children":[{"type":"page","id":"page","name":"Page 1","children":[
      {"type":"variants","id":"set01","name":"Chip","reusable":{"size":["small","large"]},"children":[
       {"type":"frame","id":"vSmal","name":"Small","reusable":{"size":"small"},"width":40,"height":20}]},
      {"type":"ref","id":"inst1","name":"Inst","ref":"set01","variant":{"size":"small"}},
      {"type":"frame","id":"board","name":"Board","width":100,"height":100}]}]}
    """#.utf8)

    private func json(_ data: Data) throws -> AnyCodable {
        try JSONDecoder().decode(AnyCodable.self, from: data)
    }

    @Test("Variants, ref.variant, axis-map reusable and strokeDash come back as written")
    func roundTrips() throws {
        let document = try PenParser.parse(Self.twoPages)
        #expect(try json(PenParser.encodeCanonical(document)) == json(Self.twoPages))
        let editable = EditableDocument(from: document)
        #expect(try json(PenParser.encodeCanonical(editable.materialize())) == json(Self.twoPages))
    }

    @Test("A ref's variant is typed, and a node's reusable says which form it takes")
    func typed() throws {
        let document = try PenParser.parse(Self.twoPages)
        guard case let .ref(data) = document.pages[0].children.first?.kind else {
            Issue.record("expected a ref")
            return
        }
        #expect(data.variant == ["size": "large"])
        let set = try #require(document.pages[1].children.first)
        #expect(set.common.reusable == .variantAxes(["size": ["small", "large"]]))
        #expect(set.common.reusable != true)
        #expect(PenNodeCommon(reusable: true).reusable == .flag(true))
    }

    @Test("A ref to a variants set draws the variant it asks for, across pages")
    func expanded() throws {
        let diagnostics = PenDiagnosticCollector()
        let document = try PenParser.parse(Self.twoPages, diagnostics: diagnostics)
        let drawn = PenRefExpander.expand(document).pages[0].children
        #expect(drawn.map(\.id).prefix(2) == ["inst1/vLarg", "inst2/vSmal"])
        #expect(diagnostics.diagnostics.allSatisfy { $0.nodeID != "inst1" })
    }

    @Test("Writes through a ref to a variants set go through")
    func overridesAccepted() throws {
        let editable = try EditableDocument(from: PenParser.parse(Self.onePage))
        try editable.apply(.overrideRoot(EditOperation.OverrideRoot(refNodeID: "inst1", properties: ["fill": .string("#FF0000")])))
        guard case let .ref(data)? = editable.nodes["inst1"]?.kind else {
            Issue.record("expected a ref")
            return
        }
        #expect(data.rootOverrides == ["fill": .string("#FF0000")])
    }

    @Test("The instance itself still moves and renames")
    func instanceStillEditable() throws {
        let editable = try EditableDocument(from: PenParser.parse(Self.onePage))
        try editable.apply(.setProperties(EditOperation.SetProperties(
            nodeID: "inst1", properties: ["common.x": .double(12), "common.name": .string("Moved")]
        )))
        #expect(editable.nodes["inst1"]?.common.name == "Moved")
    }

    @Test("A note or a browser cannot be made reusable, since Pen drops it", arguments: ["note", "browser"])
    func reusableRefused(type: String) throws {
        let editable = try EditableDocument(from: PenParser.parse(#"""
        {"version":"2.26","children":[{"type":"page","id":"page","children":[{"type":"\#(type)","id":"n"}]}]}
        """#))
        #expect(throws: EditingError.reusableNotKept(nodeID: "n", type: type)) {
            try editable.apply(.setProperties(EditOperation.SetProperties(nodeID: "n", properties: ["common.reusable": .bool(true)])))
        }
        let fresh = try PenParser.parse(#"{"version":"2.26","children":[{"type":"page","id":"p","children":[{"type":"\#(type)","id":"m","reusable":true}]}]}"#)
        let added = try #require(fresh.pages[0].children.first)
        #expect(throws: EditingError.reusableNotKept(nodeID: "m", type: type)) {
            try editable.apply(.insertNode(EditOperation.InsertNode(node: added, parentID: nil, pageID: nil)))
        }
    }

    @Test("A reusable a file already holds on a note stays, and other writes go through")
    func existingReusableKept() throws {
        let editable = try EditableDocument(from: PenParser.parse(
            #"{"version":"2.26","children":[{"type":"page","id":"p","children":[{"type":"note","id":"m","reusable":true}]}]}"#
        ))
        try editable.apply(.setProperties(EditOperation.SetProperties(nodeID: "m", properties: ["common.name": .string("A")])))
        #expect(editable.nodes["m"]?.common.reusable == true)
    }

    @Test("kind.variant writes the ref's variant, and nothing else")
    func variantIsSettable() throws {
        let node = PenNode(
            id: "inst1", common: PenNodeCommon(),
            kind: .ref(PenNode.RefData(ref: "set01", rootOverrides: ["x": .int(1)]))
        )
        let chosen = try NodePropertyCodec.setting(.dictionary(["size": .string("large")]), at: "kind.variant", on: node)
        guard case let .ref(data) = chosen.kind else {
            Issue.record("expected a ref")
            return
        }
        #expect(data.variant == ["size": "large"])
        #expect(data.rootOverrides == ["x": .int(1)])
        #expect(try NodePropertyCodec.setting(.null, at: "kind.variant", on: chosen) == node)
        #expect(throws: EditingError.self) {
            try NodePropertyCodec.setting(.string("large"), at: "kind.variant", on: node)
        }
    }
}
