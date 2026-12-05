//
//  ComponentAnalyzerForwardingTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A `codegen.props` path that walks through a nested `ref` forwards the prop to the
/// nested component's own prop (`project/2026-12-04-forwarding-props.md`).
/// `codegen-forwarding-props.pen`: `Card` holds an `ActionButton` instance, `Panel` a
/// `Card`, `Shelf` an instance of the `Chip` variants set.
struct ComponentAnalyzerForwardingTests {
    private static func prop(_ name: String, of component: String) throws -> PropDefinition {
        let document = try SwiftUIFixtures.document("codegen-forwarding-props")
        let found = try #require(ComponentAnalyzer.analyze(document).first { $0.id == component })
        return try #require(found.props.first { $0.name == name })
    }

    @Test("A path through a ref targets the ID path Pen keys the override by")
    func idPathTarget() throws {
        let label = try Self.prop("buttonLabel", of: "Crd01")
        #expect(label.targetNodeID == "Buy01/Lbl01")
        #expect(label.forward?.refID == "Buy01")
        #expect(label.forward?.componentID == "Btn01")
        #expect(label.forward?.propName == "label")
        #expect(label.forward?.leaf.id == "Lbl01")
    }

    @Test("The type is the inner prop's, and a @field walks through too")
    func typeFromInner() throws {
        #expect(try Self.prop("buttonLabel", of: "Crd01").type == .string)
        let tint = try Self.prop("buttonTint", of: "Crd01")
        #expect(tint.type == .color)
        #expect(tint.forward?.propName == "labelTint")
        #expect(tint.targetNodeID == "Buy01/Lbl01")
    }

    @Test("The default is the nested ref's own override, else the inner prop's default")
    func defaults() throws {
        // Card's button already says "Add", where ActionButton says "Go".
        #expect(try Self.prop("buttonLabel", of: "Crd01").defaultValue == .string("Add"))
        // No override of the fill: ActionButton's own.
        #expect(try Self.prop("buttonTint", of: "Crd01").defaultValue == .string("#FFFFFF"))
    }

    @Test("A path with no inner prop to forward to leaves the prop out")
    func missingInnerProp() throws {
        let document = try SwiftUIFixtures.document("codegen-forwarding-props")
        let card = try #require(ComponentAnalyzer.analyze(document).first { $0.id == "Crd01" })
        #expect(card.props.map(\.name) == ["buttonLabel", "buttonTint"])
    }

    @Test("A path may cross several refs; each component on the way declares a forwarding prop")
    func twoLevels() throws {
        let label = try Self.prop("panelLabel", of: "Pnl01")
        #expect(label.targetNodeID == "Inn01/Buy01/Lbl01")
        #expect(label.forward?.refID == "Inn01")
        #expect(label.forward?.componentID == "Crd01")
        #expect(label.forward?.propName == "buttonLabel")
        #expect(label.defaultValue == .string("Add"))
    }

    @Test("A ref to a variants set enters the variant it draws")
    func setTypedRef() throws {
        let tag = try Self.prop("tagLabel", of: "Shl01")
        #expect(tag.targetNodeID == "Tag01/LblLg")
        #expect(tag.forward?.componentID == "Chp01")
        #expect(tag.forward?.propName == "label")
        #expect(tag.type == .string)
        #expect(tag.defaultValue == .string("Tag"))
    }

    @Test("A prop that stays inside its component is not a forward")
    func localPropIsNotForwarded() throws {
        let document = try SwiftUIFixtures.document("codegen-prop-fields")
        let row = try #require(ComponentAnalyzer.analyze(document).first { $0.id == "Row01" })
        #expect(row.props.allSatisfy { $0.forward == nil })
    }

    @Test("A walk through a ref needs the document's components: without them the path stays unresolved")
    func pathWithoutRegistry() throws {
        let document = try SwiftUIFixtures.document("codegen-forwarding-props")
        let card = try #require(ComponentAnalyzer.analyze(document).first { $0.id == "Crd01" }).sourceNode
        #expect(ComponentAnalyzer.resolveDescendantPath("Buy/Label", from: card) == nil)
        let nested = NestedComponents(document: document)
        #expect(ComponentAnalyzer.resolveDescendantPath("Buy/Label", from: card, entering: nested)?.id == "Lbl01")
        #expect(ComponentAnalyzer.resolveProp("Buy/Label@fill", from: card, entering: nested).field == .fill)
    }
}
