//
//  ReactVariantSetEmitTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// React writes a Pen 2.0 variants set as one component (`codegen-variant-sets.pen`): a
/// string-literal union prop per parameter axis, a render function per resting variant
/// behind a dispatch that follows Pen's matching, and each variant's states in `states.css`
/// scoped to the variant drawn.
struct ReactVariantSetEmitTests {
    /// What one run of the pipeline the CLI runs wrote.
    struct Run {
        /// The emitted files, by path.
        let files: [GeneratedFile]
        /// The warnings and errors the emit reported.
        let diagnostics: PenDiagnosticCollector

        func content(_ path: String) throws -> String {
            try #require(files.first { $0.path == path }, "no \(path) in \(files.map(\.path))").content
        }
    }

    static func run() throws -> Run {
        TestFontRegistration.registerTestFonts()
        let document = try SwiftUIFixtures.document("codegen-variant-sets")
        let diagnostics = PenDiagnosticCollector()
        let files = ReactEmitter.emit(
            document: document,
            components: ComponentAnalyzer.analyze(document),
            pages: PageAnalyzer.analyze(document),
            theme: ThemeAnalyzer.analyze(document),
            diagnostics: diagnostics
        ).files
        return Run(files: files, diagnostics: diagnostics)
    }

    // MARK: - The component

    @Test("Each set is one component file, and the manifest lists it")
    func oneFilePerSet() throws {
        let run = try Self.run()
        for name in ["Button", "InfoCard", "Badge"] {
            #expect(run.files.contains { $0.path == "components/\(name).tsx" }, "no component \(name)")
        }
        let manifest = try run.content("manifest.json")
        #expect(manifest.contains("\"Button\""))
    }

    @Test("A parameter axis is a string-literal union prop defaulting to its first value")
    func unionProp() throws {
        let button = try Self.run().content("components/Button.tsx")
        #expect(button.contains("  size?: \"regular\" | \"large\";"))
        #expect(button.contains("  size = \"regular\","))
        // The state axis is no prop: hover and press react by themselves.
        #expect(!button.contains("state?:"))
        #expect(!button.contains("hover?:"))
        let badge = try Self.run().content("components/Badge.tsx")
        #expect(badge.contains("  tone?: \"info\" | \"warn\";"))
        #expect(badge.contains("  size?: \"s\" | \"m\";"))
    }

    @Test("The set's props are bound in every variant, and the role's props stay")
    func props() throws {
        let button = try Self.run().content("components/Button.tsx")
        #expect(button.contains("  label?: string;"))
        #expect(button.contains("  disabled?: boolean;"))
        let card = try Self.run().content("components/InfoCard.tsx")
        #expect(card.contains("  title?: string;"))
        #expect(card.contains("  subtitle?: string;"))
    }

    @Test("A render function per resting variant, not exported, behind one exported dispatch")
    func renderFunctions() throws {
        let button = try Self.run().content("components/Button.tsx")
        #expect(button.contains("\nfunction ButtonRegular({"))
        #expect(button.contains("\nfunction ButtonLarge({"))
        #expect(button.components(separatedBy: "export function").count == 2)
        #expect(button.contains("export function Button({"))
        // A state's own frame is no render function: hover and press are CSS.
        #expect(!button.contains("ButtonRegularHover"))
    }

    @Test("The dispatch follows Pen's matching: document order, then the first variant")
    func dispatchOrder() throws {
        let button = try Self.run().content("components/Button.tsx")
        let regular = try #require(button.range(of: "if (size === \"regular\") return <ButtonRegular {...props} />;"))
        let large = try #require(button.range(of: "if (size === \"large\") return <ButtonLarge {...props} />;"))
        let fallback = try #require(button.range(of: "return <ButtonRegular {...props} />;", range: large.upperBound ..< button.endIndex))
        #expect(regular.lowerBound < large.lowerBound)
        #expect(large.upperBound <= fallback.lowerBound)
    }

    @Test("A variant leaving an axis out is a wildcard in the dispatch")
    func wildcard() throws {
        let badge = try Self.run().content("components/Badge.tsx")
        #expect(badge.contains("if (tone === \"info\") return <BadgeInfo {...props} />;"))
        #expect(badge.contains("if (size === \"s\" && tone === \"warn\") return <BadgeSWarn {...props} />;"))
        #expect(badge.contains("if (size === \"m\" && tone === \"warn\") return <BadgeMWarn {...props} />;"))
        // The shadowed variant draws nothing: no request reaches it.
        #expect(!badge.contains("Shadowed"))
    }

    @Test("Variants that differ in structure each draw their own tree")
    func structure() throws {
        let card = try Self.run().content("components/InfoCard.tsx")
        let compact = try #require(card.range(of: "function InfoCardCompact({"))
        let detailed = try #require(card.range(of: "function InfoCardDetailed({"))
        #expect(!card[compact.upperBound ..< detailed.lowerBound].contains("subtitle"), "the compact variant has no subtitle")
        #expect(card[detailed.upperBound...].contains("Up 12% this month"))
        #expect(card.contains("density === \"detailed\""))
    }

    // MARK: - states.css

    @Test("Each resting variant's states are scoped to the variant drawn")
    func scopedStates() throws {
        let run = try Self.run()
        let css = try run.content("states.css")
        let button = try run.content("components/Button.tsx")
        #expect(button.contains("wc-button-regular"))
        #expect(button.contains("wc-button-large"))
        for selector in [".wc-button-regular:hover", ".wc-button-regular:active", ".wc-button-large:hover"] {
            #expect(css.contains(selector), "no \(selector) rule")
        }
        // No rule keys a state to the set alone, which would reach every variant.
        #expect(!css.contains(".wc-button:") && !css.contains(".wc-button {") && !css.contains(".wc-button["))
        // The designer's hover differs per size only by where it is drawn: each variant has its own.
        let regularHover = try #require(css.range(of: ".wc-button-regular:hover {"))
        let largeHover = try #require(css.range(of: ".wc-button-large:hover {"))
        #expect(regularHover.lowerBound != largeHover.lowerBound)
    }

    @Test("A variant with no state of its own keeps the role's smart defaults")
    func smartDefaults() throws {
        let css = try Self.run().content("states.css")
        // Large has no pressed state drawn: it falls back to the smart default, scoped to Large.
        #expect(css.contains(".wc-button-large:active {"))
    }

    @Test("A set without a role has no states")
    func roleless() throws {
        let css = try Self.run().content("states.css")
        #expect(!css.contains("wc-info-card"))
        #expect(!css.contains("wc-badge"))
    }

    // MARK: - Warnings

    @Test("The analysis's problems are forwarded as warnings")
    func problems() throws {
        let run = try Self.run()
        let warnings = run.diagnostics.diagnostics.filter { $0.stage == .codeGen && $0.severity == .warning }
        #expect(warnings.contains { $0.nodeID == "badgeInfoM" }, "the shadowed variant is reported")
    }

    // MARK: - Selection

    @Test("Asking for a set by id gives its component, and a view for a board")
    func selection() throws {
        let document = try SwiftUIFixtures.document("codegen-variant-sets")
        let code = try CodeGeneration.code(for: ["setButton", "screen"], in: document, language: .react)
        #expect(code.map(\.id) == ["setButton", "screen"])
        #expect(code.map(\.role) == [.component, .view])
        #expect(code[0].typeName == "Button")
        #expect(code[0].file.content.contains("export function Button({"))
        #expect(code[1].file.content.contains("<Button"))
    }

    // MARK: - Manifest

    @Test("The manifest names a set's parameters and its resting variants with their states")
    func manifest() throws {
        let manifest = try Self.run().content("manifest.json")
        let object = try #require(JSONSerialization.jsonObject(with: Data(manifest.utf8)) as? [String: Any])
        let components = try #require(object["components"] as? [[String: Any]])
        let button = try #require(components.first { $0["name"] as? String == "Button" })
        let variants = try #require(button["variants"] as? [[String: Any]])
        #expect(variants.count == 2)
        #expect((variants[1]["props"] as? [String: String]) == ["size": "large"])
        #expect((variants[0]["states"] as? [String]) == ["hover", "pressed", "disabled", "focused"])
        let parameters = try #require(button["parameters"] as? [[String: Any]])
        #expect(parameters.first?["name"] as? String == "size")
        #expect((button["states"] as? [String])?.contains("hover") == true)
    }
}
