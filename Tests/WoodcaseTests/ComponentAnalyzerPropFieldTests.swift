//
//  ComponentAnalyzerPropFieldTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// What a `codegen.props` entry can name beyond a text node's copy and a shape's paint:
/// an icon's glyph, the component's own root (an empty path), a second field of a node
/// (`Score@fill` is the text's color, beside `Score`'s content), and an image prop whose
/// type the instances decide. `codegen-prop-fields.pen` declares one of each.
struct ComponentAnalyzerPropFieldTests {
    private static func row() throws -> ComponentDefinition {
        let document = try SwiftUIFixtures.document("codegen-prop-fields")
        return try #require(ComponentAnalyzer.analyze(document).first { $0.id == "Row01" })
    }

    private static func prop(_ name: String) throws -> PropDefinition {
        try #require(row().props.first { $0.name == name })
    }

    @Test("An icon node's prop carries its glyph")
    func iconGlyph() throws {
        let icon = try Self.prop("icon")
        #expect(icon.type == .icon)
        #expect(icon.defaultValue == .string("star"))
        #expect(icon.targetNodeID == "Ico01")
    }

    @Test("An empty path names the component's root, whose paint the prop carries")
    func rootFill() throws {
        let background = try Self.prop("background")
        #expect(background.targetNodeID == "Row01")
        #expect(background.type == .color)
        #expect(background.defaultValue == .string("#FFFFFF"))
    }

    @Test("@fill reads a text node's color and an icon's, beside their content and glyph")
    func fieldSelector() throws {
        let score = try Self.prop("score")
        let scoreTint = try Self.prop("scoreTint")
        #expect(score.type == .string)
        #expect(scoreTint.type == .color)
        #expect(scoreTint.defaultValue == .string("#222222"))
        #expect(scoreTint.targetNodeID == score.targetNodeID)
        let iconTint = try Self.prop("iconTint")
        #expect(iconTint.type == .color)
        #expect(iconTint.targetNodeID == "Ico01")
    }

    @Test("An image prop is typed from what the instances pass, over the node's own color")
    func imageFromInstances() throws {
        let thumbnail = try Self.prop("thumbnail")
        #expect(thumbnail.type == .imageURL)
        #expect(thumbnail.defaultValue == nil)
    }

    @Test("A color prop stays a color when no instance passes an image")
    func colorWithoutImageInstances() throws {
        var document = try SwiftUIFixtures.document("codegen-prop-fields")
        document.pages[0].children.removeAll { $0.id == "Scr01" }
        let row = try #require(ComponentAnalyzer.analyze(document).first)
        #expect(row.props.first { $0.name == "thumbnail" }?.type == .color)
    }

    @Test("A path names a node called like a selector before it is read as one")
    func nodeNamedLikeSelector() throws {
        let json = ##"""
        {"version": "2.26", "children": [
          {"type": "frame", "id": "B", "name": "Box", "reusable": true, "width": 10, "height": 10,
           "metadata": {"type": "component", "_props": {"t": "Odd@fill"}},
           "children": [{"type": "text", "id": "t", "name": "Odd@fill", "content": "Hi"}]}]}
        """##
        let document = try PenParser.parse(Data(json.utf8))
        let prop = try #require(ComponentAnalyzer.analyze(document).first?.props.first)
        #expect(prop.targetNodeID == "t")
        #expect(prop.type == .string)
    }

    @Test("PropPath splits a trailing @field and leaves other paths whole")
    func propPath() {
        #expect(PropPath("A/B@fill") == PropPath(nodePath: "A/B", field: .fill))
        #expect(PropPath("@icon") == PropPath(nodePath: "", field: .icon))
        #expect(PropPath("A/B").field == nil)
        #expect(PropPath("A/B@bogus").nodePath == "A/B@bogus")
        #expect(PropPath("").nodePath.isEmpty)
    }
}
