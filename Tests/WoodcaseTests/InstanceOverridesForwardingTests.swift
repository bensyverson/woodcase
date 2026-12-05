//
//  InstanceOverridesForwardingTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// An override keyed by an ID path (`Buy01/Lbl01`) is carried by the forwarding prop that
/// names it, in ``PropMapper`` and in ``InstanceOverrides``.
struct InstanceOverridesForwardingTests {
    private static func overrides(of id: String, against component: String) throws -> InstanceOverrides {
        let document = try SwiftUIFixtures.document("codegen-forwarding-props")
        let definition = try #require(ComponentAnalyzer.analyze(document).first { $0.id == component })
        let screen = try #require(document.firstPageChildren.first { $0.id == "Scr01" })
        let ref = try #require(screen.kind.inlineChildrenIfPresent?.first { $0.id == id })
        guard case let .ref(data) = ref.kind else { throw ForwardingTestError.notARef }
        return InstanceOverrides(of: data, metadata: ref.common.metadata, against: definition)
    }

    @Test("PropMapper matches an ID-path key to the forwarding props that name it")
    func propMapper() throws {
        let document = try SwiftUIFixtures.document("codegen-forwarding-props")
        let card = try #require(ComponentAnalyzer.analyze(document).first { $0.id == "Crd01" })
        let mapped = PropMapper.map(
            overrides: ["Buy01/Lbl01": PenDescendantOverride(properties: ["content": .string("Buy"), "fill": .string("#FF0000")])],
            to: card
        )
        #expect(mapped.map(\.name) == ["buttonLabel", "buttonTint"])
        #expect(mapped.first?.value == .string("Buy"))
    }

    @Test("An override of a nested instance's prop is an argument, not an unmapped key")
    func carried() throws {
        let overrides = try Self.overrides(of: "Over1", against: "Crd01")
        #expect(overrides.unmapped.isEmpty)
        #expect(overrides.arguments.map(\.name) == ["buttonLabel", "buttonTint"])
    }

    @Test("A value equal to the default is carried and passes nothing")
    func defaultIsNoArgument() throws {
        let overrides = try Self.overrides(of: "Same1", against: "Crd01")
        #expect(overrides.unmapped.isEmpty)
        #expect(overrides.arguments.isEmpty)
    }

    @Test("A key into a nested node with no inner prop is unmapped")
    func uncarried() throws {
        #expect(try Self.overrides(of: "Hint1", against: "Crd01").unmapped == ["Buy01/Nte01"])
    }

    @Test("A two-level path is carried by the outer component's prop")
    func twoLevels() throws {
        let overrides = try Self.overrides(of: "Deep1", against: "Pnl01")
        #expect(overrides.unmapped.isEmpty)
        #expect(overrides.arguments.map(\.name) == ["panelLabel"])
    }

    @Test("A key into a set-typed nested ref is carried")
    func setTyped() throws {
        let overrides = try Self.overrides(of: "Shelf1", against: "Shl01")
        #expect(overrides.unmapped.isEmpty)
        #expect(overrides.arguments.map(\.name) == ["tagLabel"])
    }
}

private enum ForwardingTestError: Error {
    case notARef
}
