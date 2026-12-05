import Foundation
import Testing
@testable import Woodcase

/// How a dash is fitted to one side of a rectangle or frame, as Pen draws it
/// (`render-stroke-dash.pen`, measured from Pen's 2x exports, leaf jCIsgI): a whole number of
/// periods, the nearest to the side's length, scaled to fill it, starting and ending halfway
/// through the first dash.
struct PenStrokeDashFittingTests {
    private func dashes(_ lengths: [Double], along length: Double) -> [ClosedRange<Double>] {
        PenStrokeDash(lengths: lengths, phase: 0).fittedDashes(along: length)
    }

    private func expectClose(_ actual: [ClosedRange<Double>], _ expected: [ClosedRange<Double>]) {
        #expect(actual.count == expected.count, "\(actual)")
        for (a, e) in zip(actual, expected) {
            #expect(abs(a.lowerBound - e.lowerBound) < 1e-9 && abs(a.upperBound - e.upperBound) < 1e-9, "\(a) vs \(e)")
        }
    }

    @Test("A side holding whole periods starts and ends with half a dash")
    func exactSide() {
        expectClose(dashes([10, 10], along: 60), [0 ... 5, 15 ... 25, 35 ... 45, 55 ... 60])
    }

    @Test("A side between periods takes the nearest count and scales the pattern to fill it")
    func scaledSide() {
        // 57 / 20 = 2.85 → 3 periods of 19.
        expectClose(dashes([10, 10], along: 57), [0 ... 4.75, 14.25 ... 23.75, 33.25 ... 42.75, 52.25 ... 57])
    }

    @Test("Half a period rounds up, as Pen's 2.5 periods of [30, 10] along 100 draw 3")
    func halfRoundsUp() {
        expectClose(dashes([30, 10], along: 100), [0 ... 12.5, 20.8333333333333 ... 45.8333333333333, 54.1666666666667 ... 79.1666666666667, 87.5 ... 100])
    }

    @Test("An odd count of lengths repeats twice per period, as SVG reads it")
    func oddCountDoubles() {
        // [10, 5, 3] is [10, 5, 3, 10, 5, 3], 36 long: 60 holds 2 periods (scale 60 / 72).
        let s = 60.0 / 72
        let drawn = dashes([10, 5, 3], along: 60)
        #expect(drawn.count == 7)
        #expect(abs(drawn[1].lowerBound - 10 * s) < 1e-9 && abs(drawn[1].upperBound - 13 * s) < 1e-9)
        #expect(abs(drawn[2].lowerBound - 23 * s) < 1e-9 && abs(drawn[2].upperBound - 28 * s) < 1e-9)
    }

    @Test("Zero-length dashes land on both ends, for round-capped dots at the corners")
    func dotsAtEnds() throws {
        let drawn = dashes([0, 8], along: 100)
        #expect(drawn.count == 14)
        #expect(drawn.first == 0 ... 0)
        #expect(try abs(#require(drawn.last?.lowerBound) - 100) < 1e-9)
    }

    @Test("A side shorter than half a period still holds one")
    func shortSide() {
        expectClose(dashes([10, 10], along: 4), [0 ... 1, 3 ... 4])
    }

    @Test("Round-capped dots land exactly on both corners of a long side")
    func dotsLandOnCornersOfLongSides() throws {
        var misses: [String] = []
        for length in [999.7, 12345.6, 32000.3] {
            let drawn = dashes([0, 8], along: length)
            let last = try #require(drawn.last)
            if drawn.first != 0 ... 0 || length - last.upperBound >= 1e-6 {
                misses.append("\(length): last \(last)")
            }
        }
        #expect(misses.isEmpty, "\(misses)")
    }

    @Test("A dash a file may hold, of tiny lengths, is counted without trapping and not fitted")
    func tinyLengthsDoNotTrap() {
        let written = AnyCodable.array([.double(1e-300), .double(1e-300)])
        #expect(PenStrokeDash.problem(in: written) == nil, "a file may hold it")
        let dash = PenStrokeDash(lengths: [1e-300, 1e-300], phase: 0)
        #expect(dash.fittedDashCount(along: 100) > Double(PenStrokeDash.maximumFittedDashes))
        #expect(dash.fittedDashes(along: 100).isEmpty)
    }

    @Test("A side is fitted up to the most dashes, and not past it")
    func fittedUpToTheCap() {
        let dash = PenStrokeDash(lengths: [1, 1], phase: 0)
        // Each period of [1, 1] opens one dash, and the closing half dash adds one.
        let atCap = Double(PenStrokeDash.maximumFittedDashes - 1) * 2
        #expect(dash.fittedDashCount(along: atCap) == Double(PenStrokeDash.maximumFittedDashes))
        #expect(dash.fittedDashes(along: atCap).count == PenStrokeDash.maximumFittedDashes)
        #expect(dash.fittedDashes(along: atCap + 2).isEmpty)
    }
}
