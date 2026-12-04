//
//  VariantPlacementGenerationProbeTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// The expansion cache keyed on the font generation must settle once the expansion's own
/// registrations have landed, and must not drop on every call.
@MainActor
@Suite("Expansion cache and the font generation")
struct VariantPlacementGenerationProbeTests {
    @Test("A font the expansion registers itself costs one extra expansion, then the cache settles")
    func ownRegistrationSettles() throws {
        let fixture = try VariantPlacementFontTests.deferred(family: "Thrasher")
        // On disk but not registered: the first expansion registers it while placing.
        try fixture.data.write(to: fixture.file)
        fixture.editable.fonts = fixture.fonts
        let cache = fixture.editable
        _ = try cache.expandRef(nodeID: "inst1")
        let afterFirst = try #require(cache._expansionCache?.writes)
        _ = try cache.expandRef(nodeID: "inst1")
        let afterSecond = try #require(cache._expansionCache?.writes)
        _ = try cache.expandRef(nodeID: "inst1")
        _ = try cache.expandRef(nodeID: "inst1")
        let afterFourth = try #require(cache._expansionCache?.writes)
        // Known cost: the tables are stamped before the expansion registers the font, so
        // the second call drops what the first stored (afterSecond == afterFirst + 1).
        #expect(afterSecond <= afterFirst + 1)
        #expect(afterFourth == afterSecond, "the cache keeps dropping: \(afterSecond) -> \(afterFourth)")
    }
}
