//
//  VariantCodeGenExclusionTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Until code is generated for variant sets, a set is a definition: it becomes no page,
/// and nothing inside it becomes a component of its own.
struct VariantCodeGenExclusionTests {
    private static let nodes = #"""
    {"type":"variants","id":"set01","name":"Chip","reusable":{"s":["a"]},"children":[
     {"type":"frame","id":"va","name":"Fallback","reusable":true,"width":10,"height":10}]},
    {"type":"frame","id":"board","name":"Board","width":100,"height":100}
    """#

    @Test("A set is no page, and holds no component")
    func excluded() throws {
        let document = try VariantProbe.parse(Self.nodes)
        #expect(PageAnalyzer.analyze(document).map(\.name) == ["Board"])
        #expect(ComponentAnalyzer.analyze(document).isEmpty)
    }
}
