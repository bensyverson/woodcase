import CoreGraphics
import Foundation
import Testing
@testable import Woodcase

/// Pins the Core Graphics renderer's dashed strokes against Pen's exports.
///
/// `render-stroke-dash.pen` (format 2.26, `scripts/gen-stroke-dash-fixture`) has one board
/// per case of a node stroked red with a native `strokeDash`: rectangles and frames, whose
/// dashes Pen fits to each side, square and rounded, with uniform and per-side widths; and
/// an ellipse, a path, a line and a polygon, which Pen dashes continuously from where each
/// shape starts. The references are Pen's 2x exports
/// (`scripts/pen-oracle Tests/WoodcaseTests/Fixtures/render-stroke-dash.pen --scale 2`,
/// `pen` CLI 0.3.22, 2026-12-05, leaf jCIsgI).
struct PenStrokeDashSnapshotTests {
    private static let fixture = "render-stroke-dash"
    private static let fixturesDir = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .appendingPathComponent("Fixtures")

    /// Every board of the fixture, in document order, with its MAE limit at 2x.
    ///
    /// Each limit is `max(measured × 1.5, measured + 0.25)`, rounded up to a hundredth, the
    /// measured figure beside it (`swift test --filter PenStrokeDashSnapshotTests`,
    /// 2026-12-05). Before boxes were fitted side by side, the box boards measured 2.1–4.7.
    private static let artboards: [(name: String, limit: Double)] = [
        ("rect", 0.25), // measured 0.000
        ("rect-fit", 0.25), // measured 0.000
        ("rect-round", 0.29), // measured 0.039
        ("rect-round-big", 0.35), // measured 0.098
        ("rect-mixed-radii", 0.28), // measured 0.024
        ("rect-translucent", 0.25), // measured 0.000
        ("rect-inner", 0.25), // measured 0.000
        ("rect-outer", 0.25), // measured 0.000
        ("rect-dashdot", 0.28), // measured 0.026
        ("rect-odd-count", 0.28), // measured 0.028
        ("rect-long", 0.25), // measured 0.000
        ("rect-dots", 0.34), // measured 0.085
        ("frame", 0.25), // measured 0.000
        ("ellipse", 0.37), // measured 0.120
        ("path", 0.28), // measured 0.022
        ("line", 0.28), // measured 0.023
        ("polygon", 0.30), // measured 0.045
        ("perside-rect", 0.29), // measured 0.033
        ("perside-frame", 0.28), // measured 0.027
        ("perside-round", 0.36), // measured 0.107
        ("perside-outer", 0.51), // measured 0.251
    ]

    @Test("The case list names every board of the fixture")
    func caseListIsComplete() throws {
        let names = try PenSnapshotTestHelpers.artboardNames(in: Self.fixture, fixturesDir: Self.fixturesDir)
        #expect(names == Self.artboards.map(\.name))
    }

    @Test("Each dashed stroke matches Pen's render", arguments: artboards)
    func matchesPen(artboard: (name: String, limit: Double)) throws {
        let rendered = try #require(try PenSnapshotTestHelpers.renderArtboard(
            named: artboard.name, in: Self.fixture, fixturesDir: Self.fixturesDir, scale: 2
        ))
        let reference = try #require(PenSnapshotTestHelpers.loadFixtureImage(
            named: "\(Self.fixture)-\(artboard.name)", fixturesDir: Self.fixturesDir
        ))
        #expect(rendered.width == reference.width && rendered.height == reference.height)
        let mae = PenSnapshotTestHelpers.meanAbsoluteError(between: rendered, and: reference)
        print("Stroke dash \(artboard.name) @2x MAE: \(mae)")
        #expect(mae < artboard.limit, "\(artboard.name) @2x: MAE \(mae)")
    }
}
