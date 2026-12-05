//
//  SwiftUIEmitterVariantSetTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// What a Pen 2.0 variants set becomes in emitted SwiftUI, over `codegen-variant-sets.pen`:
/// one view with a nested enum per parameter axis, a body that dispatches on them in
/// Pen's matching order, and each resting variant's drawn states as its state faces; an
/// instance of the set is a call. The goldens (``SwiftUIEmitterComponentGoldenTests``) pin
/// whole files.
struct SwiftUIEmitterVariantSetTests {
    /// The fixture's emitted files by type name, and its warnings.
    private static func emitted() throws -> (files: [String: String], diagnostics: [PenDiagnostic]) {
        let collector = PenDiagnosticCollector()
        let result = try SwiftUIFixtures.emit("codegen-variant-sets", diagnostics: collector)
        var files: [String: String] = [:]
        for file in result.files where file.path.contains("/Components/") || file.path.contains("/Pages/") {
            files[URL(fileURLWithPath: file.path).deletingPathExtension().lastPathComponent] = file.content
        }
        return (files, collector.diagnostics)
    }

    private static func file(_ type: String) throws -> String {
        try #require(try emitted().files[type], "no file \(type)")
    }

    // MARK: - The view

    @Test("A set is one view struct, named by the set, with a nested enum per parameter axis")
    func oneViewPerSet() throws {
        let all = try Self.emitted().files
        #expect(all.keys.contains("ButtonView"))
        #expect(all.keys.contains("InfoCard"))
        #expect(all.keys.contains("Badge"))
        let button = try Self.file("ButtonView")
        #expect(button.contains("    public enum Size: String, CaseIterable, Sendable {\n        case regular\n        case large\n    }\n"))
        #expect(button.contains("    public let size: Size\n"))
        // The state axis is no parameter.
        #expect(!button.contains("enum State"))
    }

    @Test("The init defaults every parameter to the axis's first value, after the props and before the control's members")
    func initDefaults() throws {
        let button = try Self.file("ButtonView")
        #expect(button.contains("public init(label: String = \"Continue\", size: Size = .regular, action: @escaping () -> Void = {}) {"))
        let badge = try Self.file("Badge")
        #expect(badge.contains("public init(size: Size = .s, tone: Tone = .info) {"))
    }

    @Test("The body switches on the parameters in dispatch order, a wildcard for an axis a variant omits")
    func dispatch() throws {
        let badge = try Self.file("Badge")
        #expect(badge.contains("""
                switch (size, tone) {
                case (_, .info):
                    infoFace
                case (.s, .warn):
                    sWarnFace
                case (.m, .warn):
                    mWarnFace
                }
        """))
        let button = try Self.file("ButtonView")
        #expect(button.contains("        switch size {\n        case .regular:\n            regularBody\n        case .large:\n            largeBody\n        }\n"))
    }

    @Test("A set with one parameter and a variant per value draws no default case")
    func exhaustiveHasNoDefault() throws {
        let card = try Self.file("InfoCard")
        #expect(card.contains("switch density {"))
        #expect(!card.contains("default:"))
    }

    @Test("A shadowed variant is not drawn")
    func shadowedVariantLeftOut() throws {
        let badge = try Self.file("Badge")
        #expect(!badge.contains("Shadowed"))
    }

    @Test("A prop is bound in each variant's own tree")
    func propsPerVariant() throws {
        let card = try Self.file("InfoCard")
        #expect(card.contains("public init(subtitle: String = \"Up 12% this month\", title: String = \"Revenue\", density: Density = .compact) {"))
        // Only the detailed variant has a subtitle.
        #expect(card.contains("Text(subtitle)"))
        #expect(card.contains("Text(title)"))
    }

    @Test("Each resting variant draws its own state faces, so the button reacts by itself")
    func stateFaces() throws {
        let button = try Self.file("ButtonView")
        for face in ["regularFace", "regularHoverFace", "regularPressedFace", "largeFace", "largeHoverFace"] {
            #expect(button.contains("    private var \(face): some View {"), "no \(face)")
        }
        // (large, pressed) is not drawn: the smart default stands in.
        #expect(!button.contains("largePressedFace"))
        #expect(button.contains("private struct RegularStyle: ButtonStyle {\n        let view: ButtonView\n"))
        #expect(button.contains("private struct LargeStyle: ButtonStyle {"))
        #expect(button.contains("view.regularHoverFace"))
        #expect(button.contains("view.largeHoverFace"))
        #expect(button.contains(".buttonStyle(RegularStyle(view: self))"))
    }

    @Test("The set's problems are warnings")
    func problemsAreWarnings() throws {
        let diagnostics = try Self.emitted().diagnostics
        #expect(diagnostics.contains { $0.nodeID == "badgeInfoM" && $0.message.contains("never drawn") })
    }

    // MARK: - Previews and the catalog

    @Test("Previews show each resting variant, and each of its states")
    func previews() throws {
        let button = try Self.file("ButtonView")
        #expect(button.contains("#Preview(\"regular\") {\n    ButtonView()\n        .frame(width: 120, height: 40)\n}"))
        #expect(button.contains("#Preview(\"large\") {\n    ButtonView(size: .large)\n        .frame(width: 160, height: 56)\n}"))
        #expect(button.contains("#Preview(\"large, hover\") {\n    ButtonView(size: .large)\n        .frame(width: 160, height: 56)\n        .penControlState(.hovered)\n"))
        let badge = try Self.file("Badge")
        #expect(badge.contains("#Preview(\"m warn\") {\n    Badge(size: .m, tone: .warn)\n"))
    }

    @Test("The catalog shows each resting variant with its states")
    func catalog() throws {
        let result = try SwiftUIFixtures.emit("codegen-variant-sets")
        let sheet = try #require(result.files.first { $0.path.hasSuffix("Catalog/PenCatalogSheet.swift") }).content
        #expect(sheet.contains("PenCatalogEntry(ButtonView.self) {"))
        // Captions are derived from the values pinned, never written beside them.
        #expect(!sheet.contains("caption:"))
        #expect(sheet.contains("PenCatalogSpecimen(ButtonView.Size.large, PenControlState.hovered) {"))
        #expect(sheet.contains("PenCatalogSpecimen(ButtonView.Size.regular) {"))
        #expect(sheet.contains("PenCatalogSpecimen(Badge.Size.m, Badge.Tone.warn) {"))
        #expect(sheet.contains("PenCatalogEntry(Badge.self) {"))
    }

    // MARK: - Instances

    @Test("An instance of a set asking its defaults is a call framed to the variant it draws")
    func defaultCall() throws {
        let screen = try Self.file("Screen")
        #expect(screen.contains("ButtonView()\n                .frame(width: 120, height: 40)"))
        #expect(screen.contains("InfoCard()\n                .frame(width: 200, height: 48)"))
    }

    @Test("A non-default axis value is an argument, and the frame sizes the variant it draws")
    func argumentCall() throws {
        let screen = try Self.file("Screen")
        #expect(screen.contains("ButtonView(size: .large)\n                .frame(width: 160, height: 56)\n"))
        #expect(screen.contains("Badge(size: .m, tone: .warn)\n                .frame(width: 80, height: 24)"))
        // (info, m) is met first by the variant that omits the size, which is 60 wide.
        #expect(screen.contains("Badge(size: .m)\n                .frame(width: 60, height: 24)"))
    }

    @Test("A pinned interaction state is .penControlState on the call")
    func pinnedCall() throws {
        let screen = try Self.file("Screen")
        #expect(screen.contains("ButtonView()\n                .penControlState(.hovered)\n                .frame(width: 120, height: 40)"))
    }

    @Test("A ref to a variant node is the call that draws it")
    func variantNodeCall() throws {
        let screen = try Self.file("Screen")
        #expect(screen.contains("ButtonView(size: .large)\n                .penControlState(.hovered)\n                .frame(width: 160, height: 56)"))
    }

    @Test("An override a prop carries is an argument; an override none carries inlines the variant")
    func overrides() throws {
        let (files, diagnostics) = try Self.emitted()
        let screen = try #require(files["Screen"])
        #expect(screen.contains("ButtonView(label: \"Go\")"))
        #expect(screen.contains("InfoCard(subtitle: \"Down 3%\", title: \"Churn\", density: .detailed)"))
        #expect(diagnostics.contains { $0.nodeID == "instUnmapped" && $0.message.contains("no prop carries its overrides of lblRegDef") })
        #expect(screen.contains("woodcase: inlined from"))
        #expect(!diagnostics.contains { $0.nodeID == "instLabel" })
    }

    @Test("A state the designer did not draw for the variant inlines, with a warning")
    func undrawnState() throws {
        let diagnostics = try Self.emitted().diagnostics
        #expect(diagnostics.contains { $0.nodeID == "instUndrawn" && $0.message.contains("inlined") })
    }

    @Test("Exactly the instances that need a copy are copies")
    func onlyTwoCopies() throws {
        let screen = try Self.file("Screen")
        #expect(screen.components(separatedBy: "woodcase: inlined from").count - 1 == 2)
    }

    @Test("No set is inlined where a call draws it")
    func noInlinedCopiesOtherwise() throws {
        let diagnostics = try Self.emitted().diagnostics
        let inlined = diagnostics.filter { $0.message.contains("inlined the instance") }.compactMap(\.nodeID).sorted()
        #expect(inlined == ["instUndrawn", "instUnmapped"])
    }
}
