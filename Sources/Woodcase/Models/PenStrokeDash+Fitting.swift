//
//  PenStrokeDash+Fitting.swift
//  Woodcase
//

import Foundation

public extension PenStrokeDash {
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
    /// - Returns: The dashes in order; none for a side of no length.
    func fittedDashes(along length: Double) -> [ClosedRange<Double>] {
        let pattern = lengths.count.isMultiple(of: 2) ? lengths : lengths + lengths
        let period = pattern.reduce(0, +)
        guard length > 0, period > 0, length.isFinite else { return [] }
        let periods = max(1, (length / period).rounded(.toNearestOrAwayFromZero))
        let scale = length / (periods * period)
        let scaled = pattern.map { $0 * scale }

        var dashes: [ClosedRange<Double>] = []
        var position = -scaled[0] / 2
        // A period's worth of steps past the last, so the closing half dash is reached
        // whatever rounding leaves.
        let steps = Int(periods) * scaled.count + scaled.count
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
}
