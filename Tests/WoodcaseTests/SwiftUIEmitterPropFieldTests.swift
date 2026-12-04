//
//  SwiftUIEmitterPropFieldTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// The props a component can carry beyond text and paint, as SwiftUI declares and passes
/// them, from `codegen-prop-fields.pen`: a root fill, an icon's glyph and color, a text's
/// copy and color, and an image over a node's own color.
struct SwiftUIEmitterPropFieldTests {
    private static func files() throws -> (row: String, screen: String, warnings: [String]) {
        let diagnostics = PenDiagnosticCollector()
        let result = try SwiftUIFixtures.emit("codegen-prop-fields", diagnostics: diagnostics)
        func file(_ suffix: String) throws -> String {
            try #require(result.files.first { $0.path.hasSuffix(suffix) }).content
        }
        return try (file("Components/Row.swift"), file("Pages/Screen.swift"), diagnostics.diagnostics.map(\.message))
    }

    @Test("Each prop is declared with its Swift type and the value the component draws")
    func declarations() throws {
        let row = try Self.files().row
        #expect(row.contains("public let background: Color\n"))
        #expect(row.contains("public let icon: PenIconShape\n"))
        #expect(row.contains("public let iconTint: Color\n"))
        #expect(row.contains("public let scoreTint: Color\n"))
        #expect(row.contains("public let thumbnail: Image?\n"))
        #expect(row.contains("icon: PenIconShape = PenIconShape(file: \"lucide.ttf\", glyph: 0xE176)"))
        #expect(row.contains("thumbnail: Image? = nil"))
        #expect(row.contains("self.thumbnail = thumbnail\n"))
    }

    @Test("The body reads each prop where its node is drawn")
    func body() throws {
        let row = try Self.files().row
        #expect(row.contains("            icon\n                .fill(iconTint)"))
        #expect(row.contains(".foregroundStyle(scoreTint)"))
        #expect(row.contains(".background(background)"))
        // The component's own gray is drawn, with the image over it only when one is passed.
        #expect(row.contains(".fill(Color(hex: 0xCCCCCC))"))
        #expect(row.contains("if let thumbnail {"))
    }

    @Test("An instance's overrides are one call, with no inlined copy")
    func call() throws {
        let (_, screen, warnings) = try Self.files()
        #expect(screen.contains(
            "Row(background: Color(hex: 0xFF0000), icon: PenIconShape(file: \"lucide.ttf\", glyph: 0xE0F2), "
                + "iconTint: Color(hex: 0x00FF00), score: \"Med\", scoreTint: Color(hex: 0x0000FF), "
                + "thumbnail: Image(penResource: \"pic.png\", bundle: .module))"
        ))
        #expect(!screen.contains("woodcase: inlined"))
        #expect(!warnings.contains { $0.contains("inlined") })
    }

    @Test("An instance with no overrides passes nothing")
    func bareCall() throws {
        #expect(try Self.files().screen.contains("Row()\n"))
    }

    @Test("A color prop of a node that draws no paint is an optional layer, clear until passed")
    func paintlessNode() throws {
        let json = ##"""
        {"version": "2.17", "children": [
          {"type": "frame", "id": "B", "name": "Bar", "reusable": true, "width": 100, "height": 20,
           "metadata": {"_props": {"fill": ""}}, "children": []}]}
        """##
        let document = try PenParser.parse(Data(json.utf8))
        let result = try SwiftUIEmitter.emit(
            document: document, components: ComponentAnalyzer.analyze(document), pages: [], theme: ThemeAnalyzer.analyze(document)
        )
        let bar = try #require(result.files.first { $0.path.hasSuffix("Components/Bar.swift") }).content
        #expect(bar.contains("public let fill: Color?\n"))
        #expect(bar.contains("fill: Color? = nil"))
        #expect(bar.contains(".fill(fill ?? Color.clear)"))
    }

    @Test("A control's stored property is as optional as its init parameter")
    func controlRootFill() throws {
        let result = try SwiftUIFixtures.emit("woodcase-app")
        let button = try #require(result.files.first { $0.path.hasSuffix("Components/ActionButton.swift") }).content
        #expect(button.contains("public let background: Color?\n"))
        #expect(button.contains(".background(background ?? theme.accent"))
    }

    @Test("React keeps to the props its bodies read: no icon, no @field, no root")
    func react() throws {
        let document = try SwiftUIFixtures.document("codegen-prop-fields")
        let components = ReactEmitter.readableComponents(ComponentAnalyzer.analyze(document))
        let row = try #require(components.first)
        #expect(row.props.map(\.name) == ["score", "thumbnail"])
    }
}
