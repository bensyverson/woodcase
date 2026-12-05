//
//  PenBoxDashes+Segment.swift
//  Woodcase
//

import Foundation

extension PenBoxDashes {
    /// A piece of a box's edge: a straight run or part of a corner's circle.
    enum Segment: Friendly {
        /// A straight run from one point to another.
        case line(from: PenPoint, to: PenPoint)
        /// Part of a circle, from one angle to a larger one: clockwise on screen, where y
        /// grows downward.
        case arc(center: PenPoint, radius: Double, start: Double, end: Double)

        /// The segment's length, in points.
        var length: Double {
            switch self {
            case let .line(from, to): hypot(to.x - from.x, to.y - from.y)
            case let .arc(_, radius, start, end): radius * (end - start)
            }
        }

        /// The point `distance` along the segment.
        func point(at distance: Double) -> PenPoint {
            switch self {
            case let .line(from, to):
                let t = length > 0 ? distance / length : 0
                return PenPoint(x: from.x + (to.x - from.x) * t, y: from.y + (to.y - from.y) * t)
            case let .arc(center, radius, start, _):
                let angle = start + (radius > 0 ? distance / radius : 0)
                return PenPoint(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle))
            }
        }

        /// The unit normal pointing out of the box at `distance` along the segment.
        func outward(at distance: Double) -> PenPoint {
            switch self {
            case let .line(from, to):
                // Clockwise on screen, the outside is to the left of the direction of travel.
                let length = max(length, .leastNonzeroMagnitude)
                return PenPoint(x: (to.y - from.y) / length, y: -(to.x - from.x) / length)
            case let .arc(_, radius, start, _):
                let angle = start + (radius > 0 ? distance / radius : 0)
                return PenPoint(x: cos(angle), y: sin(angle))
            }
        }

        /// The point inside the box a region reaching in from `distance` along the segment
        /// stops at: a corner circle's center, or `depth` points in from a straight run.
        func inner(at distance: Double, depth: Double) -> PenPoint {
            switch self {
            case .line:
                let point = point(at: distance), normal = outward(at: distance)
                return PenPoint(x: point.x - normal.x * depth, y: point.y - normal.y * depth)
            case let .arc(center, _, _, _):
                return center
            }
        }

        /// The element that draws the part of the segment from `from` to `to` points along
        /// it, from wherever the outline already stands at its start.
        func element(from: Double, to: Double) -> PenShapeOutline.Element {
            switch self {
            case .line:
                .command(.line(to: point(at: to)))
            case let .arc(center, radius, start, _):
                .ellipticalArc(
                    center: center, radiusX: radius, radiusY: radius,
                    startAngle: start + from / radius, endAngle: start + to / radius, clockwise: false
                )
            }
        }
    }
}
