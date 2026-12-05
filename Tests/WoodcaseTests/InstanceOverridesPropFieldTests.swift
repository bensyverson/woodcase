//
//  InstanceOverridesPropFieldTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// ``InstanceOverrides`` counting the widened props as carriers: a root fill, an icon's
/// glyph and color, a text's content and color are arguments, not unmapped overrides.
struct InstanceOverridesPropFieldTests {
    private static func overrides(of id: String, in document: PenDocument? = nil) throws -> InstanceOverrides {
        let document = try document ?? SwiftUIFixtures.document("codegen-prop-fields")
        let component = try #require(ComponentAnalyzer.analyze(document).first { $0.id == "Row01" })
        let ref = try #require(document.pages[0].children[0].kind.inlineChildrenIfPresent?.first { $0.id == id })
        guard case let .ref(data) = ref.kind else { throw InstanceOverridesPropFieldError.notARef }
        return InstanceOverrides(of: data, metadata: ref.common.metadata, against: component)
    }

    @Test("A bare instance passes nothing")
    func plain() throws {
        let overrides = try Self.overrides(of: "Plain1")
        #expect(overrides.arguments.isEmpty)
        #expect(overrides.unmapped.isEmpty)
    }

    @Test("Root fill, icon, icon color, text, text color and image are all arguments")
    func everythingCarried() throws {
        let overrides = try Self.overrides(of: "Pass1")
        #expect(overrides.unmapped.isEmpty)
        #expect(overrides.arguments.map(\.name) == ["background", "icon", "iconTint", "score", "scoreTint", "thumbnail"])
    }

    @Test("A color override of a text with no color prop is still unmapped")
    func uncarriedColor() throws {
        let json = ##"""
        {"version": "2.26", "children": [
          {"type": "frame", "id": "S", "width": 10, "height": 10, "children": [
            {"type": "ref", "id": "i", "ref": "B", "descendants": {"t": {"content": "Yo", "fill": "#FF0000"}}}]},
          {"type": "frame", "id": "B", "name": "Box", "reusable": true, "width": 10, "height": 10,
           "metadata": {"type": "component", "_props": {"label": "T"}},
           "children": [{"type": "text", "id": "t", "name": "T", "content": "Hi"}]}]}
        """##
        let document = try PenParser.parse(Data(json.utf8))
        let component = try #require(ComponentAnalyzer.analyze(document).first { $0.id == "B" })
        let ref = try #require(document.pages[0].children[0].kind.inlineChildrenIfPresent?.first)
        guard case let .ref(data) = ref.kind else { throw InstanceOverridesPropFieldError.notARef }
        let overrides = InstanceOverrides(of: data, metadata: nil, against: component)
        #expect(overrides.unmapped == ["t"])
    }

    @Test("A root fill with no root prop is unmapped")
    func rootFillWithoutProp() throws {
        var document = try SwiftUIFixtures.document("codegen-prop-fields")
        for index in document.pages[0].children.indices where document.pages[0].children[index].id == "Row01" {
            document.pages[0].children[index].common.metadata = ["type": "component"]
        }
        #expect(try Self.overrides(of: "Pass1", in: document).unmapped.contains("fill"))
    }
}

private enum InstanceOverridesPropFieldError: Error {
    case notARef
}
