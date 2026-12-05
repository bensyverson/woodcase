//
//  PenNode+ConnectorPathWriting.swift
//  Woodcase
//

import Foundation

public extension PenNode {
    /// This connection as the `path` a file stores it as, which Pen keeps and draws; any
    /// other node as it is.
    ///
    /// The path's `geometry` is the connection drawn along `route`
    /// (``PenNode/ConnectionData/Drawing/strokedOutline``, arrowheads in
    /// ``PenNode/ConnectionData/Style/penOutlineStyle``), in the path's own frame: its `x`
    /// and `y` are the outline's top-left on the canvas, and its `width` and `height` the
    /// outline's size, so Pen stretches nothing. Every coordinate is rounded to a
    /// hundredth of a point. The stroke keys are the connection's, there is no fill, and
    /// ``PenMetadata/WoodcaseKey/connector`` holds the ends; the routing and arrowhead keys
    /// stay where they are.
    ///
    /// With no route — an end names no node, or the connection is not at the top level —
    /// the path has no geometry and no size: Pen draws nothing, as Woodcase draws nothing
    /// for it, and the connection is still read back whole.
    ///
    /// - Parameter route: The connection's route on its page's canvas, or `nil`.
    /// - Returns: The node to write.
    /// - Throws: Whatever encoding an end's extra keys throws.
    func storedAsConnectorPath(along route: ConnectionData.Route?) throws -> PenNode {
        guard case let .connection(data) = kind else { return self }
        var common = common
        var path = PenNode.PathData(
            stroke: data.stroke,
            strokeWidth: data.strokeWidth,
            strokeLinecap: data.strokeLinecap,
            strokeLinejoin: data.strokeLinejoin,
            strokeAlignment: data.strokeAlignment
        )
        if let route, let first = route.points.first, let style = connectionStyle {
            let outline = data.drawing(along: route, style: style.penOutlineStyle)?.strokedOutline
                ?? PenPath(commands: [.move(to: first)] + route.points.dropFirst().map { .line(to: $0) })
            let placed = Self.placed(outline)
            common.x = .literal(placed.frame.x)
            common.y = .literal(placed.frame.y)
            path.width = .fixed(placed.frame.width)
            path.height = .fixed(placed.frame.height)
            path.geometry = placed.path.svgPathData
        }
        var metadata = common.metadata ?? PenMetadata(type: nil)
        metadata[woodcase: .connector] = try data.ends.metadataValue()
        common.metadata = metadata
        return PenNode(id: id, common: common, kind: .path(path), extras: extras)
    }

    /// An outline on the canvas moved into its own frame, rounded to hundredths: the frame's
    /// origin is the outline's top-left.
    private static func placed(_ outline: PenPath) -> (path: PenPath, frame: PenRect) {
        func rounded(_ value: Double) -> Double {
            let hundredths = (value * 100).rounded() / 100
            return hundredths == 0 ? 0 : hundredths
        }
        let canvas = outline.mappingPoints { PenPoint(x: rounded($0.x), y: rounded($0.y)) }
        let bounds = canvas.tightBounds ?? PenRect(x: 0, y: 0, width: 0, height: 0)
        let local = canvas.mappingPoints { PenPoint(x: rounded($0.x - bounds.x), y: rounded($0.y - bounds.y)) }
        let frame = PenRect(x: bounds.x, y: bounds.y, width: rounded(bounds.width), height: rounded(bounds.height))
        return (local, frame)
    }
}
