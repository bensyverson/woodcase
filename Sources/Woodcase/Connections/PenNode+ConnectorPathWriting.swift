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
    /// hundredth of a point. The stroke keys are the connection's, and
    /// ``PenMetadata/WoodcaseKey/connector`` holds the ends beside any other key the
    /// connection's metadata kept there; the routing and arrowhead keys stay where they
    /// are. The connection's extras a path would claim are written so a read gives them
    /// back: a fill, fill rule or effect on the path, for Pen to draw
    /// (``ConnectorPathKeys/drawnOnPath``); a size, geometry or view box under the
    /// connector key's ``ConnectorPathKeys/extrasKey``, since the route owns the path's.
    ///
    /// With no route — an end names no node, or the connection is not at the top level —
    /// the path is drawn along `line`, the line its file last drew, so what Pen shows is
    /// kept; with neither, the path has no geometry and no size, and Pen draws nothing.
    /// Either way the connection is read back whole, since reading leaves the line out.
    ///
    /// - Parameters:
    ///   - route: The connection's route on its page's canvas, or `nil`.
    ///   - line: The line the connection's file last drew, written when there is no route.
    /// - Returns: The node to write.
    /// - Throws: Whatever encoding an end's extra keys throws.
    func storedAsConnectorPath(along route: ConnectionData.Route?, keeping line: PenConnectorRoutes.Line? = nil) throws -> PenNode {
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
        } else if let line {
            common.x = line.x
            common.y = line.y
            path.width = line.width
            path.height = line.height
            path.geometry = line.geometry
            path.viewBox = line.viewBox
        }
        var onPath = extras.values
        var connector: [String: AnyCodable] = [:]
        if case let .dictionary(others)? = common.metadata?[woodcase: .connector] {
            connector = others
        }
        if case let .dictionary(ends) = try data.ends.metadataValue() {
            connector.merge(ends) { _, end in end }
        }
        let kept = onPath.filter { ConnectorPathKeys.keptInConnector.contains($0.key) }
        if !kept.isEmpty {
            connector[ConnectorPathKeys.extrasKey] = .dictionary(kept)
            onPath = onPath.filter { kept[$0.key] == nil }
        }
        var metadata = common.metadata ?? PenMetadata(type: nil)
        metadata[woodcase: .connector] = .dictionary(connector)
        common.metadata = metadata
        return PenNode(id: id, common: common, kind: .path(path), extras: PenExtras(onPath))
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
