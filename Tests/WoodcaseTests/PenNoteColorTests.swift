//
//  PenNoteColorTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A note's paper color is its native `color` (format 2.22), default `#FEE484`. The
/// color Woodcase used to keep in `metadata.woodcase.tint` moves into it on read.
struct PenNoteColorTests {
    private func note(_ keys: String, version: String = "2.21", diagnostics: PenDiagnosticCollector? = nil) throws -> PenNode {
        let node = #"{"type":"note","id":"n","width":100,"height":100\#(keys)}"#
        let root = version == "2.26" ? #"{"type":"page","id":"page","children":[\#(node)]}"# : node
        let document = try PenParser.parse(#"{"version":"\#(version)","children":[\#(root)]}"#, diagnostics: diagnostics)
        return try #require(document.firstPageChildren.first)
    }

    private func color(of node: PenNode) -> PenValue<String>? {
        guard case let .note(data) = node.kind else { return nil }
        return data.color
    }

    @Test("A note's color decodes and encodes, literal or variable", arguments: ["#00FF00", "$paper"])
    func roundTrips(written: String) throws {
        let node = try note(#","color":"\#(written)""#, version: "2.26")
        #expect(color(of: node) != nil)
        let json = try String(decoding: PenParser.encodeCanonical(node), as: UTF8.self)
        #expect(json.contains(#""color": "\#(written)""#))
    }

    @Test("metadata.woodcase.tint moves to color, in a file of any version Woodcase writes over",
          arguments: ["2.21", "2.25", "2.26"])
    func tintMoves(version: String) throws {
        let node = try note(##","metadata":{"type":"woodcase","woodcase":{"tint":"#FF0000","author":"ana"}}"##, version: version)
        #expect(color(of: node) == .literal("#FF0000"))
        #expect(node.common.metadata?.extensions["woodcase"] == .dictionary(["author": .string("ana")]))
    }

    @Test("The old bare spelling of a post-it's tint moves too")
    func bareTintMoves() throws {
        let node = try note(##","metadata":{"type":"postit","tint":"#A5D6A7"}"##)
        #expect(color(of: node) == .literal("#A5D6A7"))
        #expect(node.common.metadata?.extensions["tint"] == nil)
    }

    @Test("A short or eight-digit hex tint moves as written", arguments: ["#FF0", "#FFF59D80"])
    func otherHexFormsMove(tint: String) throws {
        let node = try note(##","metadata":{"type":"woodcase","woodcase":{"tint":"\##(tint)"}}"##)
        #expect(color(of: node) == .literal(tint))
    }

    @Test("A hex tint without its # is no color, and stays")
    func bareDigitsStay() throws {
        let node = try note(#","metadata":{"type":"woodcase","woodcase":{"tint":"FFF59D"}}"#)
        #expect(color(of: node) == nil)
        #expect(node.common.metadata?.extensions["woodcase"] == .dictionary(["tint": .string("FFF59D")]))
    }

    @Test("Of a namespaced and a bare tint, the namespaced one moves")
    func namespacedTintWins() throws {
        let node = try note(##","metadata":{"type":"postit","tint":"#111111","woodcase":{"tint":"#222222"}}"##)
        #expect(color(of: node) == .literal("#222222"))
    }

    @Test("A note with a color of its own keeps it, and its metadata, untouched")
    func colorWins() throws {
        let node = try note(##","color":"#00FF00","metadata":{"type":"woodcase","woodcase":{"tint":"#FF0000"}}"##, version: "2.26")
        #expect(color(of: node) == .literal("#00FF00"))
        #expect(node.common.metadata?.extensions["woodcase"] == .dictionary(["tint": .string("#FF0000")]))
    }

    @Test("A tint that is no color is kept as it is, with a warning")
    func malformedTint() throws {
        let diagnostics = PenDiagnosticCollector()
        let node = try note(#","metadata":{"type":"woodcase","woodcase":{"tint":"red"}}"#, diagnostics: diagnostics)
        #expect(color(of: node) == nil)
        #expect(node.common.metadata?.extensions["woodcase"] == .dictionary(["tint": .string("red")]))
        #expect(diagnostics.contains(atLeast: .warning))
    }

    @Test("A ref's override of a note's tint becomes an override of its color")
    func overrideTintMoves() throws {
        let component = #"""
        {"type":"frame","id":"c","reusable":true,"width":200,"height":200,"children":[{"type":"note","id":"n","width":100,"height":100}]}
        """#
        let ref = ##"{"type":"ref","id":"r","ref":"c","descendants":{"n":{"metadata":{"type":"woodcase","woodcase":{"tint":"#FF0000"}}}}}"##
        let document = try PenParser.parse(#"{"version":"2.21","children":[\#(component),\#(ref)]}"#)
        guard case let .ref(data) = document.firstPageChildren.last?.kind else {
            Issue.record("expected a ref")
            return
        }
        #expect(data.descendants?["n"]?.properties["color"] == .string("#FF0000"))
    }

    @Test("A note draws in its color, resolving a variable, and #FEE484 without one")
    func paper() throws {
        let document = try PenParser.parse(##"""
        {"version":"2.26","variables":{"paper":{"type":"color","value":"#102030"}},"children":[{"type":"page","id":"page","children":[
         {"type":"note","id":"a","width":100,"height":100},
         {"type":"note","id":"b","width":100,"height":100,"color":"$paper"},
         {"type":"note","id":"c","width":100,"height":100,"color":"#00FF00"}]}]}
        """##)
        let resolved = PenVariableResolver.resolve(document)
        let papers = resolved.firstPageChildren.map { PenPostIt.paperColor(of: $0) }
        #expect(papers == [PenHexColor("#FEE484"), PenHexColor("#102030"), PenHexColor("#00FF00")])
    }

    @Test("The default preset is Pen's default note color")
    func defaultPreset() {
        #expect(PenPostIt.Tint.default.color == PenHexColor("#FEE484"))
    }

    @Test("A write of the retired tint key is refused, naming kind.color")
    func retiredKey() throws {
        let document = try EditableDocument(from: PenParser.parse(
            #"{"version":"2.26","children":[{"type":"page","id":"page","children":[{"type":"note","id":"n"}]}]}"#
        ))
        let target = try #require(NodeAddress("n"))
        let writes: [[String: AnyCodable]] = [
            ["common.metadata.woodcase.tint": .string("#FF0000")],
            ["common.metadata": .dictionary(["type": .string("woodcase"), "woodcase": .dictionary(["tint": .string("#FF0000")])])],
        ]
        for props in writes {
            #expect(throws: EditingError.noteTintRetired(nodeID: "n")) {
                _ = try BatchApplier.applyOne(.set(BatchOperation.SetOp(target: target, props: props)), to: document)
            }
        }
    }

    @Test("The schema says kind.color takes a color or a $color, and kind.variant an axis map")
    func schemaRows() throws {
        let color = try #require(PenSchema.table(for: .note).properties.first { $0.path == "kind.color" })
        #expect(color.shape == NodePropertyCodec.textOrVariable(.color))
        let variant = try #require(PenSchema.table(for: .ref).properties.first { $0.path == "kind.variant" })
        #expect(variant.shape.signature == "{axis: value}")
    }

    @Test("kind.color is a note property a write sets")
    func write() throws {
        let document = try EditableDocument(from: PenParser.parse(
            #"{"version":"2.26","children":[{"type":"page","id":"page","children":[{"type":"note","id":"n"}]}]}"#
        ))
        try document.apply(.setProperties(EditOperation.SetProperties(
            nodeID: "n", properties: ["kind.color": .string("#FF0000")]
        )))
        #expect(try color(of: #require(document.nodes["n"])) == .literal("#FF0000"))
    }
}
