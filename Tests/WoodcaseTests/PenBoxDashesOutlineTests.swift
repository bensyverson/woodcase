import Foundation
import Testing
@testable import Woodcase

/// A box's outline of fitted dashes (``PenBoxDashes/outline(dash:rect:corners:)``) draws
/// every dash ``PenStrokeDash/fittedDashes(along:)`` gives each side, at its full length.
struct PenBoxDashesOutlineTests {
    /// The length the outline's elements draw, lines from the current point and arcs along their circle.
    private func drawnLength(_ outline: PenShapeOutline) -> Double {
        var total = 0.0
        var current = PenPoint(x: 0, y: 0)
        for element in outline.elements {
            switch element {
            case let .command(.move(to: point)):
                current = point
            case let .command(.line(to: point)):
                total += hypot(point.x - current.x, point.y - current.y)
                current = point
            case let .ellipticalArc(center, radius, _, start, end, _):
                total += radius * abs(end - start)
                current = PenPoint(x: center.x + radius * cos(end), y: center.y + radius * sin(end))
            default:
                Issue.record("unexpected element \(element)")
            }
        }
        return total
    }

    @Test("Every dash is drawn at its length, including one that starts where a corner's arc meets the next")
    func everyDashDrawsItsLength() {
        // A pill's end is two half quarter-arcs meeting at the side's middle; [4, 6, 2, 4]
        // fitted an odd number of times starts a dash exactly there.
        let dash = PenStrokeDash(lengths: [4, 6, 2, 4], phase: 0)
        var misses: [String] = []
        for step in 0 ..< 200 {
            let height = 20 + Double(step) * 0.37
            let rect = PenRect(x: 0, y: 0, width: 200, height: height)
            let radius = height / 2
            let corners = PenCornerRadius.Corners(topLeft: radius, topRight: radius, bottomRight: radius, bottomLeft: radius)
            // The top: its straight run and two half quarter-arcs; an end: the two halves alone.
            let sides = [200 - height + Double.pi * height / 4, Double.pi * height / 4]
            let expected = [sides[0], sides[1], sides[0], sides[1]].reduce(0.0) { total, length in
                total + dash.fittedDashes(along: length).reduce(0) { $0 + $1.upperBound - $1.lowerBound }
            }
            let drawn = drawnLength(PenBoxDashes.outline(dash: dash, rect: rect, corners: corners))
            if abs(drawn - expected) > 1e-6 {
                misses.append("height \(height): drew \(drawn) of \(expected)")
            }
        }
        #expect(misses.isEmpty, "\(misses.count) misses: \(misses.prefix(5))")
    }

    @Test("A box is fitted while its four sides hold at most the most dashes")
    func fitsUpToTheCap() {
        let rect = PenRect(x: 0, y: 0, width: 400, height: 300)
        #expect(PenBoxDashes.fits(dash: PenStrokeDash(lengths: [0.5, 0.5], phase: 0), rect: rect, corners: .zero))
        #expect(!PenBoxDashes.fits(dash: PenStrokeDash(lengths: [0.1, 0.1], phase: 0), rect: rect, corners: .zero))
        #expect(!PenBoxDashes.fits(dash: PenStrokeDash(lengths: [1e-300, 1e-300], phase: 0), rect: rect, corners: .zero))
    }
}
