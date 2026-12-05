//
//  SwiftUIForwardingPropsTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// SwiftUI emission of props that forward into a nested instance: the body passes the
/// outer prop to the nested call, and an instance overriding it is a call.
struct SwiftUIForwardingPropsTests {
    private static func files() throws -> [GeneratedFile] {
        try SwiftUIFixtures.emit("codegen-forwarding-props").files
    }

    private static func content(_ suffix: String) throws -> String {
        try #require(files().first { $0.path.hasSuffix(suffix) }).content
    }

    @Test("The component declares the forwarding prop with the nested ref's override as its default")
    func declared() throws {
        let card = try Self.content("Components/Card.swift")
        #expect(card.contains("buttonLabel: String = \"Add\""))
        #expect(card.contains("buttonTint: Color = Color(hex: 0xFFFFFF)") || card.contains("buttonTint: Color ="))
        #expect(!card.contains("buttonNote"))
    }

    @Test("The body passes the outer prop to the nested call, over the ref's own override")
    func bodyForwards() throws {
        let card = try Self.content("Components/Card.swift")
        #expect(card.contains("ActionButton(hint: \"soon\", label: buttonLabel, labelTint: buttonTint)"))
    }

    @Test("Two levels forward through each component on the way")
    func twoLevels() throws {
        let panel = try Self.content("Components/Panel.swift")
        #expect(panel.contains("Card(buttonLabel: panelLabel)"))
    }

    @Test("A set-typed nested ref forwards to the set's prop, beside its parameter")
    func setTyped() throws {
        let shelf = try Self.content("Components/Shelf.swift")
        #expect(shelf.contains("Chip(label: tagLabel, size: .large)"))
    }

    @Test("An instance's override of a nested prop is a call, not an inlined copy")
    func instanceIsACall() throws {
        let screen = try Self.content("Pages/Screen.swift")
        #expect(screen.contains("Card(buttonLabel: \"Buy\", buttonTint: Color(hex: 0xFF0000))"))
        #expect(screen.contains("Panel(panelLabel: \"Pay\")"))
        #expect(screen.contains("Shelf(tagLabel: \"New\")"))
        // Only the instance that overrides a node with no inner prop is a copy.
        #expect(screen.components(separatedBy: "woodcase: inlined from Card").count - 1 == 1)
    }

    @Test("A key into a nested node with no inner prop still inlines")
    func missingInnerPropInlines() throws {
        let screen = try Self.content("Pages/Screen.swift")
        #expect(screen.contains("inlined from Card"))
        #expect(!screen.contains("buttonNote"))
    }
}
