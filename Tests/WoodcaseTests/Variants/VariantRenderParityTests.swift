//
//  VariantRenderParityTests.swift
//  WoodcaseTests
//

import CoreGraphics
import Foundation
import Testing
@testable import Woodcase

/// The Core Graphics renderer's drawing of variant instances against Pen's 1x exports
/// of the same probes.
struct VariantRenderParityTests {
    /// Flat rectangles on whole points draw exactly; the ceiling is the margin rule's
    /// floor (`project/2026-09-26-mae-margin-rule.md`).
    private static let ceiling = 0.25

    private static let boards: [(probe: String, board: String)] = [
        ("variants-selection", "c02"), ("variants-selection", "c03"),
        ("variants-selection", "c31"), ("variants-selection", "c39"),
        ("variants-overrides", "e01"), ("variants-overrides", "e04"),
        ("variants-overrides", "f04"), ("variants-overrides", "h02"),
        ("variants-paths", "r01"), ("variants-paths", "r04"), ("variants-paths", "r05"),
        ("variants-imports", "o02"), ("variants-imports", "o05"), ("variants-imports", "o07"),
    ]

    @Test("Each board draws as Pen exports it", arguments: boards)
    func rendersLikePen(probe: String, board: String) throws {
        let reference = try #require(PenSnapshotTestHelpers.loadFixtureImage(
            named: "\(probe)-\(board)", fixturesDir: VariantProbe.fixturesDir
        ))
        let document = try PenVariableResolver.resolve(VariantProbe.expanded(probe))
        let node = try #require(document.pages[0].children.first { $0.id == board || $0.id.hasPrefix("\(board)/") })
        let rects = PenLayoutEngine.layout(document)
        let rect = try #require(rects[node.id])
        let rendered = try #require(PenRenderer.render(
            document, layoutRects: rects, size: CGSize(width: rect.width, height: rect.height),
            scale: 1, rootNodeID: node.id
        ))
        #expect(rendered.width == reference.width && rendered.height == reference.height)
        let mae = PenSnapshotTestHelpers.meanAbsoluteError(between: rendered, and: reference)
        print("Variants \(probe) \(board) MAE: \(mae)")
        #expect(mae < Self.ceiling, "\(probe) \(board): MAE \(mae)")
    }
}
