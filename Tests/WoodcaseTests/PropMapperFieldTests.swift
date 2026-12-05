//
//  PropMapperFieldTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// ``PropMapper`` reading what the widened props carry: an icon's name, the root's fill
/// from the instance's own overrides, a text's color beside its content.
struct PropMapperFieldTests {
    private static func mapped(_ id: String) throws -> [PropMapper.MappedProp] {
        let document = try SwiftUIFixtures.document("codegen-prop-fields")
        let component = try #require(ComponentAnalyzer.analyze(document).first { $0.id == "Row01" })
        let ref = try #require(document.pages[0].children[0].kind.inlineChildrenIfPresent?.first { $0.id == id })
        guard case let .ref(data) = ref.kind else { throw PropMapperFieldError.notARef }
        return PropMapper.map(overrides: data.descendants ?? [:], rootOverrides: data.rootOverrides ?? [:], to: component)
    }

    @Test("An icon override is the icon's name; text and icon colors map beside their content")
    func iconAndColors() throws {
        let values = try Dictionary(uniqueKeysWithValues: Self.mapped("Pass1").map { ($0.name, $0.value) })
        #expect(values["icon"] == .icon("heart"))
        #expect(values["iconTint"] == .color(.literal("#00FF00")))
        #expect(values["score"] == .string("Med"))
        #expect(values["scoreTint"] == .color(.literal("#0000FF")))
        #expect(values["thumbnail"] == .imageURL("./images/pic.png"))
    }

    @Test("The instance's own fill is the root prop's value")
    func rootFill() throws {
        let values = try Dictionary(uniqueKeysWithValues: Self.mapped("Pass1").map { ($0.name, $0.value) })
        #expect(values["background"] == .color(.literal("#FF0000")))
    }

    @Test("An older icon_font override, iconFontName, is the icon's name too")
    func iconFontName() throws {
        let document = try SwiftUIFixtures.document("codegen-prop-fields")
        let component = try #require(ComponentAnalyzer.analyze(document).first { $0.id == "Row01" })
        let overrides = ["Ico01": PenDescendantOverride(properties: ["iconFontName": .string("bell")])]
        let result = PropMapper.map(overrides: overrides, to: component)
        #expect(result.first { $0.name == "icon" }?.value == .icon("bell"))
    }
}

private enum PropMapperFieldError: Error {
    case notARef
}
