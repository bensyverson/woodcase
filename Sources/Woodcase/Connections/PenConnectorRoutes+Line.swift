//
//  PenConnectorRoutes+Line.swift
//  Woodcase
//

import Foundation

public extension PenConnectorRoutes {
    /// The line a file's connector path draws: its place, size and geometry as written.
    ///
    /// Reading a connector path leaves these out of the connection, since the next write
    /// routes it. A connection the writer cannot route — an end naming no node, or one
    /// below the top level — is written with the line its file last drew instead
    /// (``keepingLines(drawnIn:for:)``), so a line Pen shows is not erased by a write.
    struct Line: Friendly {
        /// Creates a line.
        ///
        /// - Parameters:
        ///   - x: The path's `x`.
        ///   - y: The path's `y`.
        ///   - width: The path's `width`.
        ///   - height: The path's `height`.
        ///   - geometry: The path's `geometry`.
        ///   - viewBox: The path's `viewBox`.
        public init(
            x: PenValue<Double>? = nil,
            y: PenValue<Double>? = nil,
            width: PenSizing? = nil,
            height: PenSizing? = nil,
            geometry: String? = nil,
            viewBox: PenViewBox? = nil
        ) {
            self.x = x
            self.y = y
            self.width = width
            self.height = height
            self.geometry = geometry
            self.viewBox = viewBox
        }

        /// The path's `x`.
        public var x: PenValue<Double>?
        /// The path's `y`.
        public var y: PenValue<Double>?
        /// The path's `width`.
        public var width: PenSizing?
        /// The path's `height`.
        public var height: PenSizing?
        /// The path's `geometry`.
        public var geometry: String?
        /// The path's `viewBox`.
        public var viewBox: PenViewBox?
    }

    /// The line kept for a connection, or `nil` when none is.
    ///
    /// - Parameter connectionID: The connection's id.
    /// - Returns: The line its file last drew.
    func line(of connectionID: String) -> Line? {
        lines[connectionID]
    }
}
