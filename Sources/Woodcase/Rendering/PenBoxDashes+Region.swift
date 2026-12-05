//
//  PenBoxDashes+Region.swift
//  Woodcase
//

import CoreGraphics

extension PenBoxDashes {
    /// The open subpaths a uniform stroke on `box` strokes for `dash`
    /// (``outline(dash:rect:corners:)``), as a Core Graphics path.
    ///
    /// - Parameters:
    ///   - dash: The node's dash.
    ///   - box: The node's box and corner radii.
    /// - Returns: The dashes, to stroke with the node's width, cap and join.
    static func path(dash: PenStrokeDash, box: PenStrokeRenderer.RoundedBox) -> CGPath {
        outline(dash: dash, rect: box.rect, corners: box.corners).cgPath
    }

    /// `ring`, a per-side stroke's band (``PenStrokeRenderer/perSideRing(widths:alignment:box:)``),
    /// cut to `dash`'s dashes: each side's dashes (``regions(dash:rect:corners:reach:)``),
    /// within the quarter of the plane the box's diagonals give that side (``zone(_:of:reach:)``).
    ///
    /// - Parameters:
    ///   - ring: The band, to fill even-odd.
    ///   - dash: The node's dash.
    ///   - box: The node's box and corner radii.
    /// - Returns: The dashed band, to fill even-odd.
    static func dashedRegion(_ ring: CGPath, dash: PenStrokeDash, box: PenStrokeRenderer.RoundedBox) -> CGPath {
        let bounds = ring.boundingBox
        let reach = Double(bounds.width + bounds.height) + 1
        let mask = CGMutablePath()
        let sides = regions(dash: dash, rect: box.rect, corners: box.corners, reach: reach)
        for (index, polygons) in sides.enumerated() {
            let covered = CGMutablePath()
            for polygon in polygons {
                covered.addLines(between: polygon.map { CGPoint(x: $0.x, y: $0.y) })
                covered.closeSubpath()
            }
            let owned = CGMutablePath()
            owned.addLines(between: zone(index, of: box.rect, reach: reach).map { CGPoint(x: $0.x, y: $0.y) })
            owned.closeSubpath()
            mask.addPath(covered.normalized().intersection(owned))
        }
        return ring.intersection(mask.normalized(), using: .evenOdd)
    }
}

extension PenStrokeRenderer {
    /// A per-side stroke's band, cut into its dashes (``perSideRegion(widths:alignment:box:dash:)``),
    /// as SVG path data for a code emitter; `nil` when no side has a literal width.
    ///
    /// - Parameters:
    ///   - sides: The stroke's widths; a side naming a variable is zero.
    ///   - alignment: Where the stroke sits relative to the box's edge.
    ///   - rect: The node's box.
    ///   - corners: Its corner radii.
    ///   - dash: The node's dash.
    /// - Returns: The path data, to fill even-odd.
    static func perSideRegionPathData(
        _ sides: PenStrokeWidth.Sides, alignment: PenStrokeAlign, rect: PenRect, corners: PenCornerRadius.Corners,
        dash: PenStrokeDash
    ) -> String? {
        let widths = SideWidths(sides)
        guard !widths.isEmpty else { return nil }
        let box = RoundedBox(rect: rect, corners: corners)
        return perSideRegion(widths: widths, alignment: alignment, box: box, dash: dash).svgPathData
    }
}
