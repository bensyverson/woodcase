//
//  VariantChoiceTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// ``EditableDocument/variantChoice(ofInstance:)``: the set an instance's `variant` reaches,
/// its axes, and the values the instance asks for, as Pen resolves them — through an alias,
/// an imported set and a `ref` naming one variant (issue `CeVa1w`).
@MainActor
struct VariantChoiceTests {
    /// `btn` has axes `tone` and `size`; `alias` asks it for a large one, `toVariant` is an
    /// alias of the variant `sb`, and `card` is no set.
    private static let nodes = #"""
    {"type":"variants","id":"btn","name":"Button","reusable":{"tone":["red","blue"],"size":["s","l"]},"children":[
     {"type":"frame","id":"sr","name":"SR","reusable":{"size":"s","tone":"red"},"width":10,"height":10},
     {"type":"frame","id":"sb","name":"SB","reusable":{"size":"s","tone":"blue"},"width":20,"height":10},
     {"type":"frame","id":"lr","name":"LR","reusable":{"size":"l","tone":"red"},"width":30,"height":10},
     {"type":"frame","id":"lb","name":"LB","reusable":{"size":"l","tone":"blue"},"width":40,"height":10}]},
    {"type":"ref","id":"alias","name":"Big","ref":"btn","reusable":true,"variant":{"size":"l"}},
    {"type":"ref","id":"toVariant","name":"Blue","ref":"sb","reusable":true},
    {"type":"frame","id":"card","name":"Card","reusable":true,"width":10,"height":10},
    {"type":"ref","id":"plain","ref":"btn"},
    {"type":"ref","id":"asks","ref":"btn","variant":{"tone":"blue","size":"huge"}},
    {"type":"ref","id":"ofAlias","ref":"alias"},
    {"type":"ref","id":"ofAliasAsking","ref":"alias","variant":{"tone":"blue"}},
    {"type":"ref","id":"ofVariant","ref":"lb","variant":{"size":"s"}},
    {"type":"ref","id":"ofVariantAlias","ref":"toVariant"},
    {"type":"ref","id":"ofCard","ref":"card"},
    {"type":"ref","id":"missing","ref":"nowhere"},
    {"type":"rectangle","id":"rect","width":4,"height":4}
    """#

    private static func document() throws -> EditableDocument {
        try VariantFixture.editable(nodes)
    }

    private static let axes = [
        VariantChoice.Axis(name: "size", values: ["s", "l"]),
        VariantChoice.Axis(name: "tone", values: ["red", "blue"]),
    ]

    @Test("An instance naming a set picks from it, each axis at its first value when it asks none")
    func namesTheSet() throws {
        let choice = try #require(Self.document().variantChoice(ofInstance: "plain"))
        #expect(choice.setID == "btn")
        #expect(choice.reach == .set)
        #expect(choice.axes == Self.axes)
        #expect(choice.requested == nil)
        #expect(choice.asked == ["size": "s", "tone": "red"])
        #expect(choice.drawnVariantID == "sr")
    }

    @Test("A value the set does not declare is asked as the axis's first")
    func undeclaredValue() throws {
        let choice = try #require(Self.document().variantChoice(ofInstance: "asks"))
        #expect(choice.requested == ["tone": "blue", "size": "huge"])
        #expect(choice.asked == ["size": "s", "tone": "blue"])
        #expect(choice.drawnVariantID == "sb")
    }

    @Test("An instance of an alias asks what the alias asks, unless it writes a variant, which replaces it whole")
    func alias() throws {
        let document = try Self.document()
        let inherited = try #require(document.variantChoice(ofInstance: "ofAlias"))
        #expect(inherited.setID == "btn")
        #expect(inherited.reach == .alias)
        #expect(inherited.requested == ["size": "l"])
        #expect(inherited.asked == ["size": "l", "tone": "red"])
        #expect(inherited.drawnVariantID == "lr")
        let replaced = try #require(document.variantChoice(ofInstance: "ofAliasAsking"))
        #expect(replaced.asked == ["size": "s", "tone": "blue"])
    }

    @Test("A ref naming one variant asks its set for that variant's values, whatever variant it writes")
    func namesAVariant() throws {
        let choice = try #require(Self.document().variantChoice(ofInstance: "ofVariant"))
        #expect(choice.setID == "btn")
        #expect(choice.reach == .variant)
        #expect(choice.requested == ["size": "l", "tone": "blue"])
        #expect(choice.asked == ["size": "l", "tone": "blue"])
        #expect(choice.drawnVariantID == "lb")
    }

    @Test("An alias of a variant asks the variant's set for its values")
    func aliasOfAVariant() throws {
        let choice = try #require(Self.document().variantChoice(ofInstance: "ofVariantAlias"))
        #expect(choice.setID == "btn")
        #expect(choice.reach == .alias)
        #expect(choice.asked == ["size": "s", "tone": "blue"])
    }

    @Test("Only an instance whose chain reaches a set picks: a plain component, a missing one and a non-instance pick from nothing")
    func nothingToPick() throws {
        let document = try Self.document()
        #expect(document.variantChoice(ofInstance: "plain") != nil)
        #expect(document.variantChoice(ofInstance: "ofCard") == nil)
        #expect(document.variantChoice(ofInstance: "missing") == nil)
        #expect(document.variantChoice(ofInstance: "rect") == nil)
        #expect(document.variantChoice(ofInstance: "nope") == nil)
    }

    @Test("A pick writes the variant in force with one axis changed, dropping what the set does not declare")
    func writesAPick() throws {
        let document = try Self.document()
        let asks = try #require(document.variantChoice(ofInstance: "asks"))
        #expect(asks.writes(choosing: "l", forAxis: "size") == ["kind.variant": ["tone": "blue", "size": "l"]])
        let plain = try #require(document.variantChoice(ofInstance: "plain"))
        #expect(plain.writes(choosing: "blue", forAxis: "tone") == ["kind.variant": ["tone": "blue"]])
        let alias = try #require(document.variantChoice(ofInstance: "ofAlias"))
        #expect(alias.writes(choosing: "blue", forAxis: "tone") == ["kind.variant": ["size": "l", "tone": "blue"]])
    }

    @Test("A pick on a ref naming one variant names the set instead, asking the picked values")
    func writesAPickOnAVariantRef() throws {
        let document = try Self.document()
        let choice = try #require(document.variantChoice(ofInstance: "ofVariant"))
        let writes = choice.writes(choosing: "red", forAxis: "tone")
        #expect(writes == ["kind.ref": "btn", "kind.variant": ["size": "l", "tone": "red"]])
        let plan = try EditPlanner.plan(.set(writes), routedAt: .node(id: "ofVariant"), in: document)
        for operation in plan.operations {
            try document.apply(operation)
        }
        let after = try #require(document.variantChoice(ofInstance: "ofVariant"))
        #expect(after.reach == .set)
        #expect(after.drawnVariantID == "lr")
    }

    @Test("Every pick plans through the routed planner and draws the variant it asks for")
    func picksPlan() throws {
        for instance in ["plain", "asks", "ofAlias", "ofAliasAsking", "ofVariantAlias"] {
            let document = try Self.document()
            let choice = try #require(document.variantChoice(ofInstance: instance))
            let plan = try EditPlanner.plan(
                .set(choice.writes(choosing: "l", forAxis: "size")), routedAt: .node(id: instance), in: document
            )
            for operation in plan.operations {
                try document.apply(operation)
            }
            let after = try #require(document.variantChoice(ofInstance: instance))
            #expect(after.asked["size"] == "l", "\(instance)")
            #expect(after.asked["tone"] == choice.asked["tone"], "\(instance)")
        }
    }

    @Test("An edit of the set's axes is read at once")
    func readsAnAxisEdit() throws {
        let document = try Self.document()
        _ = document.variantChoice(ofInstance: "plain")
        try document.apply(.setProperties(.init(nodeID: "btn", properties: [
            "common.reusable": ["tone": ["blue", "red"], "size": ["s", "l"]],
        ])))
        let choice = try #require(document.variantChoice(ofInstance: "plain"))
        #expect(choice.axes.last == VariantChoice.Axis(name: "tone", values: ["blue", "red"]))
        #expect(choice.asked == ["size": "s", "tone": "blue"])
        #expect(choice.drawnVariantID == "sb")
    }

    @Test("An instance of an imported set, or of an imported variant, picks from the set under its prefixed id")
    func importedSet() throws {
        let library = try PenParser.parse(Data(#"""
        {"version":"2.26","children":[
         {"type":"variants","id":"kit","name":"Kit","reusable":{"size":["s","l"]},"children":[
          {"type":"frame","id":"ks","name":"S","reusable":{"size":"s"},"width":10,"height":10},
          {"type":"frame","id":"kl","name":"L","reusable":{"size":"l"},"width":20,"height":10}]}]}
        """#.utf8))
        let document = try EditableDocument(from: PenParser.parse(Data(#"""
        {"version":"2.26","imports":{"L":"lib.pen"},"children":[
         {"type":"ref","id":"useSet","ref":"L:kit","variant":{"size":"l"}},
         {"type":"ref","id":"useVariant","ref":"L:kl"}]}
        """#.utf8)))
        document.readContext = PenReadContext(libraries: PenLibraries(documents: ["lib.pen": library]))
        let ofSet = try #require(document.variantChoice(ofInstance: "useSet"))
        #expect(ofSet.setID == "L:kit")
        #expect(ofSet.reach == .set)
        #expect(ofSet.axes == [VariantChoice.Axis(name: "size", values: ["s", "l"])])
        #expect(ofSet.asked == ["size": "l"])
        #expect(ofSet.drawnVariantID == "L:kl")
        let ofVariant = try #require(document.variantChoice(ofInstance: "useVariant"))
        #expect(ofVariant.setID == "L:kit")
        #expect(ofVariant.reach == .variant)
        #expect(ofVariant.asked == ["size": "l"])
        #expect(ofVariant.writes(choosing: "s", forAxis: "size") == ["kind.ref": "L:kit", "kind.variant": ["size": "s"]])
    }
}
