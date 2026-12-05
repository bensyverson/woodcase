//
//  VariantCodeGenExclusionTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A variants set is one component, never a page, and nothing inside it becomes a component
/// of its own: its variants are the component's.
struct VariantCodeGenExclusionTests {
    private static let nodes = #"""
    {"type":"variants","id":"set01","name":"Chip","reusable":{"s":["a"]},"children":[
     {"type":"frame","id":"va","name":"Fallback","reusable":true,"width":10,"height":10}]},
    {"type":"frame","id":"board","name":"Board","width":100,"height":100}
    """#

    @Test("A set is no page, and is one component whose variants are not components")
    func excluded() throws {
        let document = try VariantProbe.parse(Self.nodes)
        #expect(PageAnalyzer.analyze(document).map(\.name) == ["Board"])
        let components = ComponentAnalyzer.analyze(document)
        #expect(components.map(\.name) == ["Chip"])
        #expect(components.first?.variantSet?.members.map(\.id) == ["va"])
    }
}
