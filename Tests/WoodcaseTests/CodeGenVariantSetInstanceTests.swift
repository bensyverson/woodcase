//
//  CodeGenVariantSetInstanceTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// An instance of a variants set resolves to the variant Pen draws, with the call arguments
/// and the overrides judged against that variant (`codegen-variant-sets.pen`).
struct CodeGenVariantSetInstanceTests {
    private struct Fixture {
        let components: [ComponentDefinition]
        let refs: [String: PenNode]

        init() throws {
            let document = try SwiftUIFixtures.document("codegen-variant-sets")
            components = ComponentAnalyzer.analyze(document)
            refs = Dictionary(
                PenNode.inDocumentOrder(document.allPageChildren).compactMap { node in
                    if case .ref = node.kind {
                        (node.id, node)
                    } else {
                        nil
                    }
                },
                uniquingKeysWith: { first, _ in first }
            )
        }

        func data(_ id: String) throws -> PenNode.RefData {
            guard case let .ref(data)? = refs[id]?.kind else { throw Missing(id: id) }
            return data
        }

        func component(of id: String) throws -> ComponentDefinition {
            let data = try data(id)
            return try #require(ComponentDefinition.named(by: data.ref, in: components))
        }

        func instance(_ id: String) throws -> VariantSetInstance {
            try #require(component(of: id).variantInstance(of: data(id)))
        }

        func overrides(_ id: String) throws -> InstanceOverrides {
            try InstanceOverrides(
                of: data(id), metadata: refs[id]?.common.metadata, against: component(of: id)
            )
        }

        struct Missing: Error { let id: String }
    }

    @Test("A ref naming the set asks the defaults: no arguments, the first variant")
    func defaults() throws {
        let instance = try Fixture().instance("instDefault")
        #expect(instance.arguments.isEmpty)
        #expect(instance.pinnedState == nil)
        #expect(instance.drawn.id == "btnRegularDefault")
        #expect(instance.restingVariantID == "btnRegularDefault")
        #expect(instance.callDrawsDrawn)
    }

    @Test("A non-default parameter value is an argument")
    func nonDefaultSize() throws {
        let instance = try Fixture().instance("instLarge")
        #expect(instance.arguments == ["size": "large"])
        #expect(instance.drawn.id == "btnLargeDefault")
        #expect(instance.callDrawsDrawn)
    }

    @Test("A drawn state is pinned, and the call draws the state variant")
    func pinnedState() throws {
        let instance = try Fixture().instance("instHover")
        #expect(instance.arguments.isEmpty)
        #expect(instance.pinnedState == "hover")
        #expect(instance.drawn.id == "btnRegularHover")
        #expect(instance.restingVariantID == "btnRegularDefault")
        #expect(instance.callDrawsDrawn)
    }

    @Test("A ref to a variant node is the set with that variant's values")
    func refToVariant() throws {
        let fixture = try Fixture()
        let instance = try fixture.instance("instVariantNode")
        #expect(try fixture.component(of: "instVariantNode").id == "setButton")
        #expect(instance.arguments == ["size": "large"])
        #expect(instance.pinnedState == "hover")
        #expect(instance.drawn.id == "btnLargeHover")
        #expect(instance.restingVariantID == "btnLargeDefault")
        #expect(instance.callDrawsDrawn)
    }

    @Test("A state the designer did not draw for those values: Pen's variant, and a call that would differ")
    func undrawnState() throws {
        let instance = try Fixture().instance("instUndrawn")
        #expect(instance.arguments == ["size": "large"])
        #expect(instance.pinnedState == "pressed")
        #expect(instance.drawn.id == "btnRegularDefault")
        #expect(instance.restingVariantID == "btnLargeDefault")
        #expect(!instance.callDrawsDrawn)
    }

    @Test("A wildcard variant answers every value of the axis it leaves out")
    func wildcard() throws {
        let fixture = try Fixture()
        let info = try fixture.instance("instBadgeInfo")
        #expect(info.drawn.id == "badgeInfoAny")
        #expect(info.arguments == ["size": "m"])
        #expect(info.callDrawsDrawn)
        let warn = try fixture.instance("instBadgeWarn")
        #expect(warn.drawn.id == "badgeWarnM")
        #expect(warn.arguments == ["size": "m", "tone": "warn"])
    }

    @Test("A role-less set's instance asks only parameters")
    func roleless() throws {
        let instance = try Fixture().instance("instDetailed")
        #expect(instance.arguments == ["density": "detailed"])
        #expect(instance.pinnedState == nil)
        #expect(instance.drawn.id == "cardDetailed")
    }

    @Test("A ref to something else is no instance of the set")
    func notThisSet() throws {
        let fixture = try Fixture()
        let button = try fixture.component(of: "instDefault")
        let card = try fixture.data("instCompact")
        #expect(button.variantInstance(of: card) == nil)
        #expect(ComponentDefinition.named(by: "nothing", in: fixture.components) == nil)
    }

    @Test("A prop override is carried by the drawn variant's own node")
    func carriedOverride() throws {
        let overrides = try Fixture().overrides("instLabel")
        #expect(overrides.unmapped.isEmpty)
        #expect(overrides.arguments.map(\.name) == ["label"])
        #expect(overrides.arguments.first?.value == .string("Go"))
        #expect(overrides.variant?.drawn.id == "btnRegularDefault")
    }

    @Test("An override no prop carries is unmapped")
    func unmappedOverride() throws {
        let overrides = try Fixture().overrides("instUnmapped")
        #expect(overrides.unmapped == ["lblRegDef"])
        #expect(overrides.arguments.isEmpty)
    }

    @Test("Overrides are judged against the variant drawn, with its props")
    func judgedAgainstDrawn() throws {
        let fixture = try Fixture()
        let detailed = try fixture.overrides("instDetailed")
        #expect(detailed.unmapped.isEmpty)
        #expect(detailed.arguments.map(\.name) == ["subtitle", "title"])
        // The compact variant has no subtitle: the override names a node the drawn tree lacks.
        let compact = try fixture.component(of: "instCompact")
        var data = try fixture.data("instCompact")
        data.descendants = ["subDetailed": PenDescendantOverride(properties: ["content": .string("Hi")])]
        let judged = InstanceOverrides(of: data, metadata: nil, against: compact)
        #expect(judged.unmapped == ["subDetailed"])
        #expect(judged.variant?.drawn.id == "cardCompact")
    }

    @Test("A prop override in a state variant is carried by that variant's props")
    func pinnedStateOverride() throws {
        let fixture = try Fixture()
        let button = try fixture.component(of: "instHover")
        var data = try fixture.data("instHover")
        data.descendants = ["lblRegHov": PenDescendantOverride(properties: ["content": .string("Go")])]
        let judged = InstanceOverrides(of: data, metadata: nil, against: button)
        #expect(judged.unmapped.isEmpty)
        #expect(judged.arguments.map(\.name) == ["label"])
        #expect(judged.variant?.pinnedState == "hover")
    }

    @Test("Page analysis finds a ref to a variant as a ref to its set")
    func referencedIDs() throws {
        let document = try SwiftUIFixtures.document("codegen-variant-sets")
        let components = ComponentAnalyzer.analyze(document)
        let screen = try #require(document.allPageChildren.first { $0.id == "screen" })
        let ids = PageAnalyzer.referencedComponentIDs(in: screen, among: components)
        #expect(ids == ["setButton", "setCard", "setBadge"])
        #expect(PageAnalyzer.referencedComponentIDs(in: screen).contains("btnLargeHover"))
    }
}
