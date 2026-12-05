//
//  PenStrokeDash+Fitting.swift
//  Woodcase
//

import Foundation

public extension PenStrokeDash {
    /// The most dashes a rectangle's or frame's outline is fitted with, all four sides
    /// together; past it the box is dashed continuously, as every other shape is.
    ///
    /// Fitted dashes are drawn one subpath each — by the renderer, and spelled out in SVG,
    /// React and SwiftUI code — where a continuous dash is a few numbers. A file may hold
    /// any finite lengths, so without a bound a dash of tiny lengths would build millions of
    /// subpaths, or trap converting their count. 4096 keeps every dash a designer would draw
    /// exact — `[1, 1]` round a 1000 × 1000 board is 4001 — while bounding a box's work, and
    /// a generated file's, to a few thousand pieces.
    static let maximumFittedDashes = 4096

    /// How many dashes ``fittedDashes(along:)`` draws along a side `length` points long, as
    /// a `Double`, since a dash of tiny lengths can need more than an `Int` holds; zero
    /// when it draws none.
    ///
    /// - Parameter length: The side's length, in points.
    /// - Returns: The number of dashes.
    func fittedDashCount(along length: Double) -> Double {
        guard let fit = fit(along: length) else { return 0 }
        // Each period opens `count / 2` dashes; the closing half dash adds one.
        return fit.periods * Double(fit.pattern.count / 2) + 1
    }

    /// The dashes Pen draws along one side of a rectangle or frame `length` points long, as
    /// distances along the side.
    ///
    /// Format 2.25 fits a box's dash to each side (Pen's exports, `render-stroke-dash.pen`):
    /// the side holds the whole number of periods nearest its length — at least one, half a
    /// period rounding up — scaled to fill it exactly, and starts and ends halfway through the
    /// first dash, so every corner is the middle of a dash. An odd count of lengths repeats
    /// twice per period, as SVG reads it. A zero-length dash is kept, for round-capped dots.
    ///
    /// - Parameter length: The side's length, in points.
    /// - Returns: The dashes in order; none for a side of no length, or one that would hold
    ///   more than ``maximumFittedDashes``.
    func fittedDashes(along length: Double) -> [ClosedRange<Double>] {
        guard let fit = fit(along: length), fittedDashCount(along: length) <= Double(Self.maximumFittedDashes)
        else { return [] }
        let scale = length / (fit.periods * fit.period)
        let scaled = fit.pattern.map { $0 * scale }

        var dashes: [ClosedRange<Double>] = []
        var position = -scaled[0] / 2
        // A period's worth of steps past the last, so the closing half dash is reached
        // whatever rounding leaves. The count is bounded above, so `periods` fits an `Int`.
        let steps = Int(fit.periods) * scaled.count + scaled.count
        // Sums drift by a few ulps; a dash that starts within it of the end still lands there.
        let tolerance = length * 1e-9
        for step in 0 ..< steps where position <= length + tolerance {
            let end = position + scaled[step % scaled.count]
            if step.isMultiple(of: 2), end >= 0 {
                let start = min(max(0, position), length)
                dashes.append(start ... max(start, min(length, end)))
            }
            position = end
        }
        return dashes
    }

    // MARK: - Private

    /// The pattern a side repeats — an odd count of lengths doubled — its period, and the
    /// whole periods a side `length` points long holds; `nil` when it holds none.
    private func fit(along length: Double) -> (pattern: [Double], period: Double, periods: Double)? {
        let pattern = lengths.count.isMultiple(of: 2) ? lengths : lengths + lengths
        let period = pattern.reduce(0, +)
        guard length > 0, period > 0, length.isFinite, period.isFinite else { return nil }
        let periods = max(1, (length / period).rounded(.toNearestOrAwayFromZero))
        guard periods.isFinite else { return nil }
        return (pattern, period, periods)
    }
}
