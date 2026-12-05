//
//  SwiftUINodeEmitter+FittedDash.swift
//  Woodcase
//

extension SwiftUINodeEmitter {
    /// The shape of a box's dashes fitted to each side (``PenBoxDashes``), declared on the
    /// page, or `nil` where they cannot be drawn exactly: a box whose size is only known at
    /// layout time, a stroke not centered on the edge, whose clip to the box's outline a
    /// shape of dashes cannot give, or a dash of more than ``PenStrokeDash/maximumFittedDashes``,
    /// which the renderer dashes continuously too. There the stroke keeps SwiftUI's own dash, which runs
    /// continuously from where SwiftUI starts the outline.
    ///
    /// - Parameters:
    ///   - dash: The node's dash.
    ///   - alignment: The stroke's alignment.
    ///   - shape: The node's outline, whose corners say it is a box.
    ///   - box: The node's box.
    ///   - nodeID: The node's id, which keys the declaration.
    /// - Returns: The view that draws the dashes' outline, to stroke without a dash.
    func fittedDashShape(
        _ dash: PenStrokeDash, alignment: PenStrokeAlign, shape: Outline, box: FillBox, nodeID: String
    ) -> String? {
        guard alignment == .center, let corners = shape.corners,
              let width = box.width, let height = box.height, width > 0, height > 0
        else { return nil }
        let rect = PenRect(x: 0, y: 0, width: width, height: height)
        guard PenBoxDashes.fits(dash: dash, rect: rect, corners: corners) else { return nil }
        let outline = PenBoxDashes.outline(dash: dash, rect: rect, corners: corners)
        let name = shapes.declare(nodeID: "\(nodeID) dashes", label: "\(nodeID) dashes") { name in
            let size = "CGSize(width: \(SwiftUIPathCode.number(width)), height: \(SwiftUIPathCode.number(height)))"
            return [
                "/// The \(SwiftUILiteral.string(nodeID)) stroke's dashes, fitted to each side of its "
                    + "\(SwiftUIPathCode.number(width)) × \(SwiftUIPathCode.number(height)) box as Pen draws them.",
                "private struct \(name): Shape {",
                "    func path(in rect: CGRect) -> Path {",
                "        var path = Path()",
            ] + SwiftUIPathCode.statements(outline).map { "        \($0)" } + [
                "        return path.penFitted(from: \(size), to: rect)",
                "    }",
                "}",
            ]
        }
        // A box under a point is stroked in a box padding grows: draw the dashes back where its outline is.
        return "\(name)()\(shape.flatOutset?.modifier ?? "")"
    }
}
