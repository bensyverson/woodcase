//
//  VariantSelectionTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Which variant a `ref` draws, for the cases no Pen probe can hold — Pen refuses the
/// file, or answers by the order of a JSON object — and the index behind the choice.
struct VariantSelectionTests {
    private static let chip = #"""
    {"type":"variants","id":"chip","reusable":{"size":["s","l"],"tone":["r","b"]},"children":[
     {"type":"rectangle","id":"sr","reusable":{"size":"s","tone":"r"},"width":10,"height":10},
     {"type":"frame","id":"wrap","children":[
      {"type":"rectangle","id":"lb","reusable":{"size":"l","tone":"b","odd":"x"},"width":20,"height":10}]},
     {"type":"variants","id":"inner","reusable":{"k":["a"]},"children":[
      {"type":"rectangle","id":"deep","reusable":true,"width":30,"height":10}]},
     {"type":"rectangle","id":"any","reusable":{"size":"huge"},"width":40,"height":10},
     {"type":"rectangle","id":"loose","width":50,"height":10}]}
    """#

    private func index() throws -> ComponentVariantIndex {
        try ComponentVariantIndex(registry: PenRefExpander.buildRegistry(from: VariantProbe.parse(Self.chip).allPageChildren))
    }

    @Test("A set's variants are its outermost reusables, in document order, nested sets apart")
    func members() throws {
        let index = try index()
        #expect(index.sets["chip"]?.members.map(\.id) == ["sr", "lb", "any"])
        #expect(index.sets["inner"]?.members.map(\.id) == ["deep"])
        #expect(index.setOfMember["deep"] == "inner")
        #expect(index.vertex(of: "lb") == "chip")
        #expect(index.vertex(of: "chip") == "chip")
        #expect(index.vertex(of: "loose") == "loose")
    }

    @Test("A variant's undeclared axes and values constrain nothing, as Pen reads them")
    func sanitized() throws {
        let members = try #require(try index().sets["chip"]?.members)
        #expect(members.map(\.values) == [["size": "s", "tone": "r"], ["size": "l", "tone": "b"], [:]])
    }

    @Test(
        "A ref takes the first variant matching its axes, omitted ones at their default",
        arguments: [
            ([:], "sr"), (["size": "l", "tone": "b"], "lb"), (["size": "l"], "any"),
            (["size": "huge"], "sr"), (["nope": "x", "tone": "b", "size": "l"], "lb"),
        ] as [([String: String], String)]
    )
    func selects(variant: [String: String], member: String) throws {
        #expect(try index().variant(of: "chip", asking: variant) == member)
        #expect(try index().variant(of: "chip", asking: nil) == "sr")
    }

    @Test("With no match the first variant is drawn")
    func noMatch() throws {
        let nodes = #"""
        {"type":"variants","id":"set","reusable":{"s":["a","b","c"]},"children":[
         {"type":"rectangle","id":"vb","reusable":{"s":"b"},"width":10,"height":10},
         {"type":"rectangle","id":"vc","reusable":{"s":"c"},"width":20,"height":10}]},
        {"type":"ref","id":"one","ref":"set"}
        """#
        #expect(try VariantProbe.drawn("one", in: nodes).id == "one/vb")
    }

    @Test("A ref to a variant is a ref to its set asking for the variant's own axes")
    func directVariant() throws {
        let index = try index()
        let direct = index.canonical(PenNode.RefData(ref: "lb", variant: ["size": "s"]))
        #expect(direct.ref == "chip")
        #expect(direct.variant == ["size": "l", "tone": "b"])
        let catchAll = index.canonical(PenNode.RefData(ref: "any", variant: ["size": "l"]))
        #expect(catchAll.ref == "chip")
        #expect(catchAll.variant == nil)
        let other = PenNode.RefData(ref: "loose", variant: ["size": "l"])
        #expect(index.canonical(other) == other)
    }

    @Test("A set with no variants resolves to nothing, and the ref stays")
    func emptySet() throws {
        let nodes = #"""
        {"type":"variants","id":"set","reusable":{"s":["a"]},"children":[{"type":"rectangle","id":"x"}]},
        {"type":"ref","id":"one","ref":"set"}
        """#
        #expect(try VariantProbe.drawn("one", in: nodes).kind.typeName == "ref")
    }

    @Test(
        "A variant that places its own set, directly or through a sibling or a component, is a loop",
        arguments: [
            #"{"type":"ref","id":"in","ref":"set"}"#,
            #"{"type":"ref","id":"in","ref":"va"}"#,
            #"{"type":"ref","id":"in","ref":"card"}"#,
        ]
    )
    func loops(inner: String) throws {
        let nodes = #"""
        {"type":"variants","id":"set","reusable":{"s":["a","b"]},"children":[
         {"type":"rectangle","id":"va","reusable":{"s":"a"},"width":10,"height":10},
         {"type":"frame","id":"vb","reusable":{"s":"b"},"children":[\#(inner)]}]},
        {"type":"frame","id":"card","reusable":true,"children":[{"type":"ref","id":"back","ref":"set","variant":{"s":"b"}}]},
        {"type":"ref","id":"one","ref":"set","variant":{"s":"b"}}
        """#
        let document = try VariantProbe.parse(nodes)
        let loops = ComponentLoopIndex(registry: PenRefExpander.buildRegistry(from: document.allPageChildren))
        #expect(loops.hasLoops)
        let drawn = try VariantProbe.drawn("one", in: nodes)
        #expect(drawn.id == "one/vb")
        #expect(PenRefExpander.expand(document, for: .canvas).firstPageChildren.count == 3)
    }

    @Test("Two keys that reach one node after a switch: the key that names it wins")
    func directKeyWins() throws {
        let nodes = #"""
        {"type":"variants","id":"set","reusable":{"s":["a","b"]},"children":[
         {"type":"frame","id":"va","reusable":{"s":"a"},"children":[{"type":"rectangle","id":"ka","name":"K"}]},
         {"type":"frame","id":"vb","reusable":{"s":"b"},"children":[{"type":"rectangle","id":"kb","name":"K"}]}]},
        {"type":"ref","id":"one","ref":"set","variant":{"s":"b"},
         "descendants":{"ka":{"width":7,"height":8},"kb":{"width":9}}}
        """#
        let drawn = try VariantProbe.drawn("one", in: nodes)
        let child = try #require(drawn.kind.inlineChildren.first)
        guard case let .rectangle(data) = child.kind else {
            Issue.record("expected a rectangle")
            return
        }
        #expect(data.width == .fixed(9))
        #expect(data.height == .fixed(8))
    }

    @MainActor
    @Test("A key carries to the same-named node of the variant drawn, and lint counts it as applying")
    func carriedKeyApplies() throws {
        let document = try VariantProbe.document("variants-overrides")
        let editable = EditableDocument(from: document)
        let findings = try DocumentLinter.findings(in: editable)
        let dropped = Set(findings.filter { $0.check == .overrideTargetNotFound }.compactMap(\.nodeID))
        // e01 carries `sDot` to `lDot`; e03's `sOnly` has no namesake; f09's key reaches
        // a nested instance that carries it.
        #expect(dropped.contains("e03"))
        #expect(!dropped.contains("e01"))
        #expect(!dropped.contains("f09"))
        #expect(!dropped.contains("f04"))
    }
}
