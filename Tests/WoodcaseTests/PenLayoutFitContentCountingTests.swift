//
//  PenLayoutFitContentCountingTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Pins which children a flex container's `fit_content` counts, per axis, as format 2.26
/// words it and headless Pen 0.3.22 lays it out: hidden, absolute and `fill_container`
/// children don't count, and when none does the size is the fallback, without padding.
///
/// The fixtures are `scripts/gen-parity-probe`'s and the expected rects are Pen's
/// (`scripts/pen-oracle <fixture>`). See `project/2026-12-03-pen-0.3.22-parity.md`.
struct PenLayoutFitContentCountingTests {
    private struct Row: Decodable {
        let x, y, width, height: Double
    }

    private static func url(_ name: String, _ extension: String) throws -> URL {
        try #require(Bundle.module.url(forResource: name, withExtension: `extension`, subdirectory: "Fixtures"))
    }

    @Test(
        "Every enabled node lands where headless Pen 0.3.22 lays it out",
        arguments: ["flex-hug-counting", "flex-hug-edges"]
    )
    func matchesPen(fixture: String) throws {
        let document = try PenParser.parse(contentsOf: Self.url(fixture, "pen"))
        let expected = try JSONDecoder().decode(
            [String: Row].self, from: Data(contentsOf: Self.url("\(fixture).layout", "json"))
        )
        let rects = PenLayoutEngine.layout(document)

        // Pen keeps a rect for a hidden node too; Woodcase gives it none.
        let hidden: Set = ["rh", "ch", "h1", "n3"]
        for (id, pen) in expected.sorted(by: { $0.key < $1.key }) where !hidden.contains(id) {
            let rect = try #require(rects[id], "no rect for \(id)")
            let actual = [rect.x, rect.y, rect.width, rect.height]
            let wanted = [pen.x, pen.y, pen.width, pen.height]
            #expect(
                zip(actual, wanted).allSatisfy { abs($0 - $1) < 0.001 },
                "\(id): \(actual), Pen \(wanted)"
            )
        }
    }
}
