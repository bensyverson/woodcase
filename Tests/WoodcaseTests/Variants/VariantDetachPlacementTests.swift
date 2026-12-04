//
//  VariantDetachPlacementTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// The detaches of one run expand against one cache, so a set many of them place is
/// laid out once.
@MainActor
struct VariantDetachPlacementTests {
    @Test("Planning several detaches of a set lays it out once")
    func laidOutOnce() throws {
        let instances = (1 ... 3).map { #"{"type":"ref","id":"inst\#($0)","ref":"set01","variant":{"s":"b"}}"# }
        let document = try VariantFixture.editable(([VariantFixture.set] + instances).joined(separator: ","))
        var layouts = 0
        let cache = PenRefExpander.ResolverCache(
            loops: document.componentLoopIndex,
            placement: VariantPlacement(tables: document.placementTables()) { _ in layouts += 1 }
        )
        let plans = try document.detachPlans(for: ["inst1", "inst2", "inst3"], cache: cache)
        #expect(layouts == 1)
        // The second variant of a set with no gap sits past the first.
        #expect(plans.map(\.subtree.common.x) == Array(repeating: .literal(40), count: 3))
    }
}
