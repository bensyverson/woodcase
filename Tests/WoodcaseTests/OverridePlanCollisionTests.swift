//
//  OverridePlanCollisionTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A path into a nested `ref` the instance repoints and a key of the component it repointed
/// away from can hand down to one key of that ref; which wins may not depend on the order a
/// dictionary happens to iterate in.
struct OverridePlanCollisionTests {
    @Test("The repointed path wins over the authored component's key", arguments: (0 ..< 32).map { "Id\($0)" })
    func repointedPathWins(id: String) throws {
        let json = """
        {"version": "2.21", "children": [
          {"id": "Dot", "type": "frame", "reusable": true, "children": [
            {"id": "Hole", "type": "frame", "slot": [], "children": []}]},
          {"id": "Box", "type": "frame", "reusable": true, "children": [
            {"id": "Sub", "type": "ref", "ref": "Dot", "descendants": {"Hole": {"children": [
              {"id": "\(id)", "type": "rectangle"}]}}}]},
          {"id": "Mid", "type": "frame", "reusable": true, "children": [{"id": "Nn", "type": "ref", "ref": "Box"}]},
          {"id": "Top", "type": "frame", "reusable": true, "children": [{"id": "Mm", "type": "ref", "ref": "Mid"}]}
        ]}
        """
        let registry = try PenRefExpander.buildRegistry(from: PenParser.parse(Data(json.utf8)).pages[0].children)
        let component = try #require(registry["Mid"])
        let resolver = PenOverrideKeyResolver(component: component, registry: registry)
        let kept = "Nn/Sub/\(id)"
        #expect(resolver.handOff(of: kept) == .init(instanceID: "Nn", key: id))

        let plan = PenRefExpander.OverridePlan(overrides: [
            "Nn": PenDescendantOverride(properties: ["ref": .string("Dot")]),
            kept: PenDescendantOverride(properties: ["opacity": .double(0.1)]),
            "Nn/\(id)": PenDescendantOverride(properties: ["opacity": .double(0.9)]),
        ]) { resolver }

        #expect(plan.nested["Nn"]?[id]?.properties["opacity"] == .double(0.9))
    }
}
