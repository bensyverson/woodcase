//
//  PenBoxDashes.swift
//  Woodcase
//

import Foundation

/// The dashes of a rectangle's or frame's stroke, fitted to each side as Pen draws them.
///
/// Format 2.25 dashes a box side by side (``PenStrokeDash/fittedDashes(along:)``). A side runs
/// clockwise from the middle of one corner to the middle of the next — a square corner's
/// middle is the corner itself, a rounded one's the midpoint of its arc — so the top runs
/// from the top-left corner to the top-right, and each corner is the middle of one dash
/// shared by its two sides. Measured from Pen's exports (`render-stroke-dash.pen`, leaf
/// jCIsgI): the dashes run along the box's edge whatever the alignment, their ends square to
/// it — radial on a rounded corner — and a uniform stroke's corner dash turns the corner with
/// the stroke's join. A per-side stroke's band is cut by the same dashes (``dashedRegion(_:dash:box:)``).
///
/// Every other shape is dashed continuously from where it starts (``PenStrokeRenderer/Style/dashed(_:)``).
enum PenBoxDashes {
    /// Whether `dash` is fitted to the box's sides: whether its four sides together hold at
    /// most ``PenStrokeDash/maximumFittedDashes``. A box past it is dashed continuously,
    /// as every other shape is, on every target.
    ///
    /// - Parameters:
    ///   - dash: The node's dash.
    ///   - rect: The node's box.
    ///   - corners: Its corner radii, before clamping to the box.
    /// - Returns: Whether the box's dashes are fitted.
    static func fits(dash: PenStrokeDash, rect: PenRect, corners: PenCornerRadius.Corners) -> Bool {
        let count = sides(of: rect, corners: corners).reduce(0.0) { $0 + dash.fittedDashCount(along: length(of: $1)) }
        return count <= Double(PenStrokeDash.maximumFittedDashes)
    }

    /// The open subpaths a uniform stroke on a box strokes for `dash`: one per dash, each
    /// corner's dash one subpath turning its corner.
    ///
    /// - Parameters:
    ///   - dash: The node's dash.
    ///   - rect: The node's box.
    ///   - corners: Its corner radii, before clamping to the box.
    /// - Returns: The dashes, to stroke with the node's width, cap and join.
    static func outline(dash: PenStrokeDash, rect: PenRect, corners: PenCornerRadius.Corners) -> PenShapeOutline {
        let sides = sides(of: rect, corners: corners)
        let dashes = sides.map { dash.fittedDashes(along: length(of: $0)) }
        var elements: [PenShapeOutline.Element] = []
        let epsilon = 1e-6
        // The dash that closes a side continues into the next side's first. The first
        // side's opening dash is drawn last, as the end of the dash that closes the last.
        let opensAtCorner = dashes[0].first.map { $0.lowerBound < epsilon } ?? false
        let closesAtCorner = dashes[3].last.map { length(of: sides[3]) - $0.upperBound < epsilon } ?? false
        let wrapsFirst = opensAtCorner && closesAtCorner
        var open = false
        for (index, side) in sides.enumerated() {
            for (number, range) in dashes[index].enumerated() where !(index == 0 && number == 0 && wrapsFirst) {
                add(side, range, continuing: open && range.lowerBound < epsilon, to: &elements)
                open = length(of: side) - range.upperBound < epsilon
            }
            if dashes[index].isEmpty {
                open = false
            }
        }
        if wrapsFirst, let first = dashes[0].first {
            add(sides[0], first, continuing: open, to: &elements)
        }
        return PenShapeOutline(elements: elements)
    }

    /// The polygons each side's dashes cover, side by side clockwise from the top: each
    /// reaches from `reach` outside the edge, square to it — radially on a rounded corner —
    /// to the corner's center or `min(width, height) / 2` inside a straight run.
    ///
    /// - Parameters:
    ///   - dash: The node's dash.
    ///   - rect: The node's box.
    ///   - corners: Its corner radii, before clamping to the box.
    ///   - reach: How far outside the edge the polygons reach.
    /// - Returns: Four lists of polygons, one per side.
    static func regions(dash: PenStrokeDash, rect: PenRect, corners: PenCornerRadius.Corners, reach: Double) -> [[[PenPoint]]] {
        let depth = min(rect.width, rect.height) / 2
        return sides(of: rect, corners: corners).map { side in
            dash.fittedDashes(along: length(of: side)).compactMap { range in
                range.upperBound > range.lowerBound ? region(side, range, depth: depth, reach: reach) : nil
            }
        }
    }

    /// The quarter of the plane side `index` (clockwise from the top) owns: bounded by the
    /// box's diagonals at 45° from each corner, which meet the corner arcs at their middles.
    ///
    /// - Parameters:
    ///   - index: The side, 0 for the top.
    ///   - rect: The node's box.
    ///   - reach: How far outside the box the zone reaches.
    /// - Returns: The zone's four corners.
    static func zone(_ index: Int, of rect: PenRect, reach: Double) -> [PenPoint] {
        let half = min(rect.width, rect.height) / 2
        let corners = [
            PenPoint(x: rect.x, y: rect.y), PenPoint(x: rect.x + rect.width, y: rect.y),
            PenPoint(x: rect.x + rect.width, y: rect.y + rect.height), PenPoint(x: rect.x, y: rect.y + rect.height),
        ]
        let center = PenPoint(x: rect.x + rect.width / 2, y: rect.y + rect.height / 2)
        // `amount` from `corner` along its diagonal: out of the box when positive, in when negative.
        func along(_ corner: PenPoint, _ amount: Double) -> PenPoint {
            PenPoint(
                x: corner.x + (corner.x < center.x ? -amount : amount),
                y: corner.y + (corner.y < center.y ? -amount : amount)
            )
        }
        let first = corners[index], second = corners[(index + 1) % 4]
        return [along(first, reach), along(second, reach), along(second, -half), along(first, -half)]
    }

    // MARK: - Private

    /// The box's four sides, clockwise from the top: each the segments from the middle of
    /// one corner to the middle of the next.
    private static func sides(of rect: PenRect, corners: PenCornerRadius.Corners) -> [[Segment]] {
        let (minX, minY, maxX, maxY) = (rect.x, rect.y, rect.x + rect.width, rect.y + rect.height)
        let limit = min(rect.width, rect.height) / 2
        let r = [corners.topLeft, corners.topRight, corners.bottomRight, corners.bottomLeft].map { max(0, min($0, limit)) }
        let centers = [
            PenPoint(x: minX + r[0], y: minY + r[0]), PenPoint(x: maxX - r[1], y: minY + r[1]),
            PenPoint(x: maxX - r[2], y: maxY - r[2]), PenPoint(x: minX + r[3], y: maxY - r[3]),
        ]
        let lines: [(PenPoint, PenPoint)] = [
            (PenPoint(x: minX + r[0], y: minY), PenPoint(x: maxX - r[1], y: minY)),
            (PenPoint(x: maxX, y: minY + r[1]), PenPoint(x: maxX, y: maxY - r[2])),
            (PenPoint(x: maxX - r[2], y: maxY), PenPoint(x: minX + r[3], y: maxY)),
            (PenPoint(x: minX, y: maxY - r[3]), PenPoint(x: minX, y: minY + r[0])),
        ]
        let quarter = Double.pi / 2
        return (0 ..< 4).map { side in
            let before = side, after = (side + 1) % 4
            // The angle of the side's outward normal: up, right, down, left, increasing.
            let normal = quarter * Double(side + 3)
            var segments: [Segment] = []
            if r[before] > 0 {
                segments.append(.arc(center: centers[before], radius: r[before], start: normal - quarter / 2, end: normal))
            }
            let line = Segment.line(from: lines[side].0, to: lines[side].1)
            if line.length > 0 {
                segments.append(line)
            }
            if r[after] > 0 {
                segments.append(.arc(center: centers[after], radius: r[after], start: normal, end: normal + quarter / 2))
            }
            return segments
        }
    }

    /// A side's length, in points.
    private static func length(of side: [Segment]) -> Double {
        side.reduce(0) { $0 + $1.length }
    }

    /// Appends the part of `side` that `range` spans, starting a subpath unless `continuing`
    /// one; a zero-length part is a point, for a cap to draw.
    private static func add(
        _ side: [Segment], _ range: ClosedRange<Double>, continuing: Bool, to elements: inout [PenShapeOutline.Element]
    ) {
        var offset = 0.0
        var started = continuing
        for segment in side {
            let length = segment.length
            defer { offset += length }
            guard range.lowerBound <= offset + length + 1e-9 else { continue }
            let a = min(max(range.lowerBound - offset, 0), length), b = max(a, min(range.upperBound - offset, length))
            // A dash that starts where this segment ends starts on the next one; only a
            // zero-length dash is a point.
            if !started, a == b, range.upperBound > range.lowerBound {
                continue
            }
            if !started {
                elements.append(.command(.move(to: segment.point(at: a))))
                started = true
                if a == b {
                    elements.append(.command(.line(to: segment.point(at: a))))
                    return
                }
            }
            if b > a {
                elements.append(segment.element(from: a, to: b))
            }
            if range.upperBound <= offset + length {
                return
            }
        }
    }

    /// The polygon the part of `side` that `range` spans covers, from `reach` outside the
    /// edge to a corner's center, or `depth` inside a straight run.
    private static func region(_ side: [Segment], _ range: ClosedRange<Double>, depth: Double, reach: Double) -> [PenPoint]? {
        var outer: [PenPoint] = [], inner: [PenPoint] = []
        var offset = 0.0
        for segment in side {
            let length = segment.length
            defer { offset += length }
            guard range.lowerBound <= offset + length, range.upperBound >= offset else { continue }
            let a = max(range.lowerBound - offset, 0), b = min(range.upperBound - offset, length)
            // An arc is sampled every 2 points of its length.
            let steps: Int = if case .arc = segment {
                max(1, Int(ceil((b - a) / 2)))
            } else {
                1
            }
            for step in 0 ... steps {
                let distance = a + (b - a) * Double(step) / Double(steps)
                let point = segment.point(at: distance), normal = segment.outward(at: distance)
                outer.append(PenPoint(x: point.x + normal.x * reach, y: point.y + normal.y * reach))
                inner.append(segment.inner(at: distance, depth: depth))
            }
        }
        return outer.count > 1 ? outer + inner.reversed() : nil
    }
}
