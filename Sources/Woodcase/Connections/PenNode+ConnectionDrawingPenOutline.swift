//
//  PenNode+ConnectionDrawingPenOutline.swift
//  Woodcase
//

import Foundation

public extension PenNode.ConnectionData.Style {
    /// The style the `path` a file stores a connection as is drawn with, for Pen.
    ///
    /// The path is stroked and never filled — a fill would also fill an elbow's polygon —
    /// so a triangle, which Woodcase fills, is shown as the open chevron of the same size:
    /// an arrow either way. A chevron and a circle keep their own shape.
    var penOutlineStyle: Self {
        func stroked(_ arrowhead: PenNode.ConnectionData.Arrowhead) -> PenNode.ConnectionData.Arrowhead {
            arrowhead == .triangle ? .chevron : arrowhead
        }
        return Self(routing: routing, startArrowhead: stroked(startArrowhead), endArrowhead: stroked(endArrowhead))
    }
}

public extension PenNode.ConnectionData.Drawing {
    /// The drawing as one path to stroke and never fill, on the canvas: the line, then each
    /// arrowhead as its own subpath — a chevron's arms open, a triangle's outline closed, a
    /// circle's outline. The line stops at a circle's edge, so it does not run through the
    /// ring.
    ///
    /// This is what the `path` a file stores a connection as draws in Pen
    /// (``PenNode/ConnectionData/Style/penOutlineStyle``); Woodcase draws the connection
    /// itself from ``line`` and ``arrowheads``.
    var strokedOutline: PenPath {
        var line = line
        if case let .disc(_, radius)? = end {
            line = PenNode.ConnectionData.cutting(line, by: radius)
        }
        if case let .disc(_, radius)? = start {
            line = PenNode.ConnectionData.cutting(line.reversed(), by: radius).reversed()
        }
        var commands = Self.polyline(line)
        for shape in arrowheads {
            switch shape {
            case let .stroked(points):
                commands += Self.polyline(points)
            case let .filled(points):
                commands += Self.polyline(points) + [.close]
            case let .disc(center, radius):
                commands += Self.circle(center: center, radius: radius)
            }
        }
        return PenPath(commands: commands)
    }

    /// A polyline's commands: a move to its first point, a line to each other.
    private static func polyline(_ points: [PenPoint]) -> [PenPathCommand] {
        guard let first = points.first else { return [] }
        return [.move(to: first)] + points.dropFirst().map { .line(to: $0) }
    }

    /// A circle as four cubic Béziers, starting at its rightmost point and closed.
    private static func circle(center: PenPoint, radius: Double) -> [PenPathCommand] {
        // The control distance that makes a quarter Bézier meet the circle at 45°.
        let handle = radius * 0.552_284_749_830_793_6
        func at(_ dx: Double, _ dy: Double) -> PenPoint {
            PenPoint(x: center.x + dx, y: center.y + dy)
        }
        return [
            .move(to: at(radius, 0)),
            .cubicCurve(to: at(0, radius), control1: at(radius, handle), control2: at(handle, radius)),
            .cubicCurve(to: at(-radius, 0), control1: at(-handle, radius), control2: at(-radius, handle)),
            .cubicCurve(to: at(0, -radius), control1: at(-radius, -handle), control2: at(-handle, -radius)),
            .cubicCurve(to: at(radius, 0), control1: at(handle, -radius), control2: at(radius, -handle)),
            .close,
        ]
    }
}
