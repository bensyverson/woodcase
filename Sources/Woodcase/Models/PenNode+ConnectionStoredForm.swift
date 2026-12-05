//
//  PenNode+ConnectionStoredForm.swift
//  Woodcase
//

import Foundation

extension PenNode {
    /// The keys of a connector path's `metadata.woodcase.connector` object, and which of a
    /// connection's extras the path is written with.
    ///
    /// A connection's extra a `path` would claim cannot ride on the path as an extra: the
    /// next read would take it as the path's own. Those Pen draws (``drawnOnPath``) are
    /// written as the path's own keys, so a shadow or a fill shows in Pen and a Pen user's
    /// restyle comes back as the connection's extra; the rest, which the route owns
    /// (``keptInConnector``), are kept under ``extrasKey``.
    enum ConnectorPathKeys {
        /// The key under which the connection's extras that the route owns are kept.
        static let extrasKey = "extras"

        /// The keys of ``ConnectionData/Ends``, which the connection's payload holds.
        static let endKeys: Set<String> = ["source", "target"]

        /// A path's keys Pen draws and a connection does not claim: written on the path,
        /// and read back as the connection's extras.
        static let drawnOnPath: Set<String> = ["fill", "fillRule", "effect"]

        /// A path's keys a connection does not claim and the route owns: a connection's
        /// extra with one of these names is kept under ``extrasKey``.
        static let keptInConnector: Set<String> = {
            let path = PenNode.claimedKeys[.path] ?? []
            let connection = PenNode.claimedKeys[.connection] ?? []
            return path.subtracting(connection).subtracting(drawnOnPath)
        }()
    }

    /// A connection's shared properties as Woodcase holds them, whatever it was read
    /// from: no `x` or `y`, which play no part in drawing a connection and which a file
    /// does not store, and its metadata typed as Woodcase writes it
    /// (`PenMetadata.typedForWriting()`).
    ///
    /// Applied at every decode of a connection — a legacy `connection` node, an agent's,
    /// a connector path — and to every node an edit stores, so a connection written and
    /// read back is the connection written.
    ///
    /// - Parameter common: The connection's shared properties as read.
    /// - Returns: The properties as held.
    static func connectionCommon(_ common: PenNodeCommon) -> PenNodeCommon {
        var common = common
        common.x = nil
        common.y = nil
        common.metadata = common.metadata?.typedForWriting()
        return common
    }
}
