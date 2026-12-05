//
//  NearMissTierTests.swift
//  WoodcaseTests
//

import Testing
@testable import Woodcase

/// A near miss offers only its nearest tier, and a short word that begins exactly one
/// candidate is offered that candidate (issues dMrRxM and f3Jdbd).
@Suite("Near misses: tiers and prefixes")
struct NearMissTierTests {
    @Test("Only the nearest tier of names is offered")
    func nearestTierOnly() {
        #expect(NearMiss.nearest(to: "S1Title", among: ["S1 Title", "Title", "Title"]) == ["S1 Title"])
    }

    @Test("A word of three or more letters that begins exactly one candidate is offered it")
    func uniquePrefix() {
        #expect(NearMiss.nearest(to: "warn", among: ["notice", "warning", "error"]) == ["warning"])
        #expect(NearMiss.nearest(to: "WARN", among: ["notice", "warning", "error"]) == ["warning"])
    }
}
