//
//  VariantPlacementFontArrivalTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A source expanded before its fonts are downloaded places an instance of a variants
/// set in the wrong face; ``PenBoardSource/Combinations/source(under:preparing:)``
/// expands again once the fonts have arrived.
@MainActor
@Suite("Variant placement when fonts arrive after expansion")
struct VariantPlacementFontArrivalTests {
    @Test("A source is expanded again once the preparation registered a font")
    func reexpandsAfterArrival() async throws {
        let fixture = try VariantPlacementFontTests.deferred(family: "Reaching")
        fixture.editable.fonts = fixture.fonts
        let combinations = PenBoardSource.Combinations(of: fixture.editable)
        let source = await combinations.source(under: [:]) { _ in try? fixture.install() }
        let x = try #require(PenLayoutEngine.node(id: "inst1/vb", in: source.document.allPageChildren)?.common.x?.literalValue)
        #expect(x > 200, "the instance was placed before the font arrived: \(x)")
    }
}
