//
//  CodeGenVariantSetAnalysisTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// ``ComponentAnalyzer`` reads a variants set as one component (`codegen-variant-sets.pen`).
struct CodeGenVariantSetAnalysisTests {
    private func components() throws -> [ComponentDefinition] {
        try ComponentAnalyzer.analyze(SwiftUIFixtures.document("codegen-variant-sets"))
    }

    private func component(_ name: String) throws -> ComponentDefinition {
        try #require(components().first { $0.name == name })
    }

    @Test("A set yields one definition, named by the set, whose source node is the set")
    func onePerSet() throws {
        let all = try components()
        #expect(all.map(\.name) == ["Badge", "Button", "InfoCard"])
        #expect(all.allSatisfy { $0.isVariantSet })
        let button = try component("Button")
        #expect(button.id == "setButton")
        #expect(button.sourceNode.isVariantSet)
        #expect(button.role == .button)
    }

    @Test("The state axis of a role's set is not a parameter")
    func buttonAxes() throws {
        let set = try #require(component("Button").variantSet)
        #expect(set.parameters == [VariantParameter(name: "size", values: ["regular", "large"])])
        #expect(set.parameters.first?.defaultValue == "regular")
        #expect(set.stateAxis == VariantStateAxis(name: "state", resting: "default", states: ["hover", "pressed"]))
    }

    @Test("Resting variants come in dispatch order with the values they ask for")
    func buttonResting() throws {
        let set = try #require(component("Button").variantSet)
        #expect(set.variants.map(\.node.id) == ["btnRegularDefault", "btnLargeDefault"])
        #expect(set.variants.map(\.asks) == [["size": "regular"], ["size": "large"]])
        #expect(set.variants[1].node.asks == ["size": "large", "state": "default"])
        #expect(set.members.map(\.id) == [
            "btnRegularDefault", "btnRegularHover", "btnRegularPressed", "btnLargeDefault", "btnLargeHover",
        ])
        #expect(set.problems.isEmpty)
    }

    @Test("Each resting variant's drawn states are state definitions, then the smart defaults fill the gaps")
    func buttonStates() throws {
        let set = try #require(component("Button").variantSet)
        let regular = set.variants[0].states
        #expect(regular.map(\.name) == ["hover", "pressed", "disabled", "focused"])
        #expect(regular.map(\.source) == [.designerOverride, .designerOverride, .smartDefault, .smartDefault])
        #expect(regular[0].trigger == .hover)
        #expect(regular[0].variantNode?.id == "btnRegularHover")
        #expect(regular[0].isStructural == false)
        #expect(!regular[0].deltas.isEmpty)
        #expect(regular[2].variantNode == nil)
        #expect(set.variants[0].stateNodes.keys.sorted() == ["hover", "pressed"])

        // (large, pressed) is not drawn: that state falls back to the smart default.
        let large = set.variants[1].states
        #expect(large.map(\.name) == ["hover", "pressed", "disabled", "focused"])
        #expect(large.map(\.source) == [.designerOverride, .smartDefault, .smartDefault, .smartDefault])
        #expect(large[0].variantNode?.id == "btnLargeHover")
    }

    @Test("A state definition diffs the state variant against its own resting variant")
    func stateDeltas() throws {
        let set = try #require(component("Button").variantSet)
        let regular = try #require(set.variants[0].states.first { $0.name == "hover" })
        let large = try #require(set.variants[1].states.first { $0.name == "hover" })
        let expected = try NodeDiffer.diff(
            base: set.variants[1].node.sourceNode, variant: #require(large.variantNode)
        )
        #expect(large.deltas == expected.deltas)
        #expect(regular.deltas.count == large.deltas.count)
    }

    @Test("Props bind by name path in every variant, typed from the first variant that resolves each")
    func buttonProps() throws {
        let button = try component("Button")
        let label = try #require(button.props.first)
        #expect(button.props.map(\.name) == ["label"])
        #expect(label.path == "Label")
        #expect(label.type == .string)
        #expect(label.targetNodeID == "lblRegDef")
        let set = try #require(button.variantSet)
        #expect(set.variants[1].node.props.map(\.targetNodeID) == ["lblLarDef"])
        #expect(set.variants[0].stateNodes["hover"]?.props.map(\.targetNodeID) == ["lblRegHov"])
        #expect(set.members.map { $0.props.count } == [1, 1, 1, 1, 1])
    }

    @Test("A role-less set has no state axis and its variants may differ in structure")
    func cardSet() throws {
        let card = try component("InfoCard")
        let set = try #require(card.variantSet)
        #expect(card.role == nil)
        #expect(set.stateAxis == nil)
        #expect(set.parameters == [VariantParameter(name: "density", values: ["compact", "detailed"])])
        #expect(set.variants.map(\.asks) == [["density": "compact"], ["density": "detailed"]])
        #expect(set.variants.allSatisfy { $0.states.isEmpty && $0.stateNodes.isEmpty })
        // The props are declared on the set; a path that resolves in one variant only is still a prop.
        #expect(card.props.map(\.name) == ["subtitle", "title"])
        #expect(card.props.first { $0.name == "subtitle" }?.targetNodeID == "subDetailed")
        #expect(set.variants[0].node.props.map(\.name) == ["title"])
        #expect(set.variants[1].node.props.map(\.name) == ["subtitle", "title"])
    }

    @Test("A variant leaving an axis out is a wildcard, and a shadowed variant is left out with a problem")
    func badgeSet() throws {
        let set = try #require(component("Badge").variantSet)
        #expect(set.parameters.map(\.name) == ["size", "tone"])
        #expect(set.variants.map(\.node.id) == ["badgeInfoAny", "badgeWarnS", "badgeWarnM"])
        #expect(set.variants.map(\.asks) == [["tone": "info"], ["tone": "warn", "size": "s"], ["tone": "warn", "size": "m"]])
        #expect(!set.members.contains { $0.id == "badgeInfoM" })
        let problem = try #require(set.problems.first)
        #expect(set.problems.count == 1)
        #expect(problem.nodeID == "badgeInfoM")
        #expect(problem.message.contains("badgeInfoAny"))
    }

    // MARK: - Inline documents

    private func set(_ children: String) throws -> [ComponentDefinition] {
        try ComponentAnalyzer.analyze(PenParser.parse(Data(#"""
        {"version":"2.26","children":[{"type":"page","id":"page","name":"Page 1","children":[\#(children)]}]}
        """#.utf8)))
    }

    private func variant(_ id: String, _ axes: String, label: String = "Label") -> String {
        """
        {"type":"frame","id":"\(id)","name":"\(id)","reusable":\(axes),"width":100,"height":40,"children":[
         {"type":"text","id":"\(id)T","name":"\(label)","content":"x"}]}
        """
    }

    @Test("Without a role an axis named for a state is a parameter")
    func noRoleNoStateAxis() throws {
        let all = try set("""
        {"type":"variants","id":"s1","name":"Chip","reusable":{"state":["default","hover"]},"children":[
         \(variant("a", #"{"state":"default"}"#)), \(variant("b", #"{"state":"hover"}"#))]}
        """)
        let chip = try #require(all.first?.variantSet)
        #expect(chip.stateAxis == nil)
        #expect(chip.parameters.map(\.name) == ["state"])
    }

    @Test("Two axes that qualify: the first is the state axis, the other a parameter with a problem")
    func twoStateAxes() throws {
        let all = try set("""
        {"type":"variants","id":"s1","name":"Chip","reusable":{"mode":["rest","hover"],"state":["default","pressed"]},
         "metadata":{"type":"woodcase","woodcase":{"role":"button"}},"children":[
         \(variant("a", #"{"mode":"rest","state":"default"}"#)), \(variant("b", #"{"mode":"hover","state":"default"}"#))]}
        """)
        let chip = try #require(all.first?.variantSet)
        #expect(chip.stateAxis?.name == "mode")
        #expect(chip.parameters.map(\.name) == ["state"])
        #expect(chip.problems.contains { $0.nodeID == "s1" })
    }

    @Test("The role comes from the set, else from its first variant's root")
    func roleFromFirstVariant() throws {
        let all = try set("""
        {"type":"variants","id":"s1","name":"Chip","reusable":{"state":["default","hover"]},"children":[
         {"type":"frame","id":"a","name":"a","reusable":{"state":"default"},"width":10,"height":10,
          "metadata":{"type":"woodcase","woodcase":{"role":"button"}}},
         \(variant("b", #"{"state":"hover"}"#))]}
        """)
        #expect(all.first?.role == .button)
        #expect(all.first?.variantSet?.stateAxis?.states == ["hover"])
    }

    @Test("A prop whose path resolves in no variant is dropped with a problem")
    func unresolvedProp() throws {
        let all = try set("""
        {"type":"variants","id":"s1","name":"Chip","reusable":{"size":["s","m"]},
         "metadata":{"type":"woodcase","woodcase":{"props":{"label":"Label","ghost":"Nowhere"}}},"children":[
         \(variant("a", #"{"size":"s"}"#)), \(variant("b", #"{"size":"m"}"#))]}
        """)
        let chip = try #require(all.first)
        #expect(chip.props.map(\.name) == ["label"])
        #expect(chip.variantSet?.problems.map(\.nodeID) == ["s1"])
        #expect(chip.variantSet?.problems.first?.message.contains("ghost") == true)
    }

    @Test("Props declared on the first variant bind in every variant when the set declares none")
    func propsFromFirstVariant() throws {
        let all = try set("""
        {"type":"variants","id":"s1","name":"Chip","reusable":{"size":["s","m"]},"children":[
         {"type":"frame","id":"a","name":"a","reusable":{"size":"s"},"width":10,"height":10,
          "metadata":{"type":"woodcase","woodcase":{"props":{"label":"Label"}}},"children":[
          {"type":"text","id":"aT","name":"Label","content":"x"}]},
         \(variant("b", #"{"size":"m"}"#))]}
        """)
        let chip = try #require(all.first)
        #expect(chip.props.map(\.name) == ["label"])
        #expect(chip.variantSet?.variants[1].node.props.map(\.targetNodeID) == ["bT"])
    }

    @Test("{Name}:{state} siblings of a set are ignored, with a problem")
    func siblingsIgnored() throws {
        let all = try set("""
        {"type":"variants","id":"s1","name":"Chip","reusable":{"size":["s","m"]},"children":[
         \(variant("a", #"{"size":"s"}"#)), \(variant("b", #"{"size":"m"}"#))]},
        {"type":"frame","id":"sib","name":"Chip:hover","width":10,"height":10}
        """)
        let chip = try #require(all.first { $0.name == "Chip" })
        #expect(chip.variantSet?.problems.contains { $0.nodeID == "sib" } == true)
        #expect(chip.variantSet?.variants.allSatisfy { $0.states.isEmpty } == true)
    }

    @Test("A set nested in a variant keeps its own component; a plain reusable beside sets is unchanged")
    func nestedSet() throws {
        let all = try set("""
        {"type":"variants","id":"outer","name":"Outer","reusable":{"size":["s","m"]},"children":[
         {"type":"frame","id":"oa","name":"oa","reusable":{"size":"s"},"width":100,"height":100,"children":[
          {"type":"variants","id":"inner","name":"Inner","reusable":{"tone":["a","b"]},"children":[
           \(variant("ia", #"{"tone":"a"}"#)), \(variant("ib", #"{"tone":"b"}"#))]}]},
         \(variant("ob", #"{"size":"m"}"#))]},
        {"type":"frame","id":"plain","name":"Plain","reusable":true,"width":10,"height":10}
        """)
        #expect(all.map(\.name) == ["Inner", "Outer", "Plain"])
        #expect(all.first { $0.name == "Inner" }?.variantSet?.variants.map(\.node.id) == ["ia", "ib"])
        #expect(all.first { $0.name == "Outer" }?.variantSet?.variants.map(\.node.id) == ["oa", "ob"])
        #expect(all.first { $0.name == "Plain" }?.isVariantSet == false)
    }

    @Test("A set's name is numbered against a plain component's like any other")
    func names() throws {
        let all = try set("""
        {"type":"frame","id":"plain","name":"Chip","reusable":true,"width":10,"height":10},
        {"type":"variants","id":"s1","name":"Chip","reusable":{"size":["s","m"]},"children":[
         \(variant("a", #"{"size":"s"}"#)), \(variant("b", #"{"size":"m"}"#))]}
        """)
        #expect(Set(all.map(\.name)) == ["Chip", "Chip2"])
    }
}
