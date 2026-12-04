//
//  PenMeshGridHugeProbeTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A mesh with no `points` and a huge `columns × rows` is refused before any grid is
/// built (review of cf41eeb): building the even grid ahead of the count check costs
/// memory in `columns × rows`, for a file that is refused anyway.
struct PenMeshGridHugeProbeTests {
    @Test("A pointless mesh with a huge grid and too few colors is refused without building the grid")
    func hugeGrid() {
        let fill = PenFill.PenMeshGradientFill(columns: 3_000_000, rows: 1, colors: [.literal("#ff0000")])
        let clock = ContinuousClock()
        var refused = false
        let took = clock.measure {
            do { _ = try PenMeshGrid(fill) } catch { refused = true }
        }
        #expect(refused)
        #expect(took < .milliseconds(100))
    }
}
