//
//  PenMeshDefaultPointsTests.swift
//  WoodcaseTests
//

import CoreGraphics
import Foundation
import Testing
@testable import Woodcase

/// Pins a mesh gradient with no `points` against headless Pen 0.3.22, which draws it on
/// the even grid (format 2.26: "Defaults to an even grid").
///
/// The fixture is `scripts/gen-parity-probe`'s and the references are Pen's exports:
///
/// ```
/// scripts/pen-oracle Tests/WoodcaseTests/Fixtures/render-mesh-default-points.pen --scale 2
/// ```
struct PenMeshDefaultPointsTests {
    private static let fixture = "render-mesh-default-points"

    /// Above both boards' measured MAE, by the margin rule
    /// (`project/2026-09-26-mae-margin-rule.md`): 0.37 and 0.38 on 2026-12-03.
    private static let limit = 0.63

    @Test("A mesh with no points paints as Pen paints it", arguments: ["mNoPts", "m3x3"])
    func matchesPen(artboard: String) async throws {
        let directory = PenMeshMalformedPointSnapshotTests.fixturesDir
        let rendered = try #require(try PenSnapshotTestHelpers.renderArtboard(
            named: artboard, in: Self.fixture, fixturesDir: directory, scale: 2
        ))
        let reference = try #require(PenSnapshotTestHelpers.loadFixtureImage(
            named: "\(Self.fixture)-\(artboard)", fixturesDir: directory
        ))
        #expect(rendered.width == reference.width && rendered.height == reference.height)
        let mae = PenSnapshotTestHelpers.meanAbsoluteError(between: rendered, and: reference)
        await MAEReport.shared.record(id: "mesh-default-points-\(artboard)", mae: mae, limit: Self.limit)
        #expect(mae <= Self.limit, "\(artboard): MAE \(mae), pinned at \(Self.limit)")
    }
}
