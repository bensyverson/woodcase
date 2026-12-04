//
//  ComponentCatalogTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// The listing of a document's components, each set with its axes and variants.
@MainActor
struct ComponentCatalogTests {
    private static let nodes = #"""
    {"type":"variants","id":"set01","name":"Chip","reusable":{"tone":["red","blue"],"size":["s","l"]},"children":[
     {"type":"frame","id":"va","name":"A","reusable":{"tone":"red","size":"s"}},
     {"type":"frame","id":"vb","name":"B","reusable":true}]},
    {"type":"frame","id":"card1","name":"Card","reusable":true,"children":[
     {"type":"ref","id":"nest","name":"Nest","ref":"set01"}]},
    {"type":"ref","id":"inst1","name":"Inst","ref":"set01","variant":{"size":"l"}},
    {"type":"ref","id":"inst2","name":"Direct","ref":"va"},
    {"type":"frame","id":"plain","name":"Plain"}
    """#

    private static func catalog() throws -> ComponentCatalog {
        try ComponentCatalog(of: VariantFixture.editable(nodes))
    }

    @Test("Each component, a set with its axes and its variants with their values")
    func entries() throws {
        let entries = try Self.catalog().components
        #expect(entries.map(\.id) == ["set01", "card1"])
        let set = try #require(entries.first)
        #expect(set.kind == .variants)
        #expect(set.axes == ["tone": ["red", "blue"], "size": ["s", "l"]])
        #expect(set.instances == 3)
        #expect(set.variants?.map(\.id) == ["va", "vb"])
        #expect(set.variants?.first?.values == ["tone": "red", "size": "s"])
        #expect(set.variants?.first?.instances == 1)
        #expect(entries.last?.kind == .component)
        #expect(entries.last?.instances == 0)
    }

    @Test("One line a component, variants indented under their set")
    func text() throws {
        #expect(try Self.catalog().text == """
        Chip  set01  variants  size=s|l tone=red|blue  3 instances
          Chip/A  va  variant  size=s tone=red  1 instance
          Chip/B  vb  variant  any  0 instances
        Card  card1  component  0 instances
        """)
    }

    @Test("A document with none says so")
    func empty() throws {
        let catalog = try ComponentCatalog(of: VariantFixture.editable(#"{"type":"frame","id":"f","name":"F"}"#))
        #expect(catalog.components.isEmpty)
        #expect(catalog.text.contains("no components"))
    }
}
