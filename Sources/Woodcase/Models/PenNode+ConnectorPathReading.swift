//
//  PenNode+ConnectorPathReading.swift
//  Woodcase
//

import Foundation

extension PenNode {
    /// The connection a `path` carrying ``PenMetadata/WoodcaseKey/connector`` stores, or
    /// `nil` for any other path.
    ///
    /// A file stores each connection as such a path (``storedAsConnectorPath(along:)``), so
    /// reading one gives the connection back: its ends from the key, its stroke keys from
    /// the path — a restyle in Pen is kept. Everything else the path holds is the route
    /// Woodcase last drew, or a reshape in Pen that the next write routes over: the key,
    /// `x`, `y`, the size, the geometry, any fill and effects are left out, so a connection
    /// written and read back is the connection written.
    ///
    /// - Parameters:
    ///   - path: The path's payload.
    ///   - common: The path's shared properties.
    ///   - mode: How strictly the key is read. From a file a key that is not two ends, each
    ///     with a path and a known anchor, leaves an ordinary path, drawn as it is; authored,
    ///     it is refused.
    ///   - codingPath: Where the node is, for a refusal.
    /// - Returns: The connection's shared properties and kind, or `nil`.
    /// - Throws: `DecodingError` for an authored key that is not two ends.
    static func connection(
        storedIn path: PathData,
        common: PenNodeCommon,
        mode: PenDecodingMode,
        codingPath: [any CodingKey]
    ) throws -> (common: PenNodeCommon, kind: Kind)? {
        guard var metadata = common.metadata, let value = metadata[woodcase: .connector] else { return nil }
        let ends: ConnectionData.Ends
        do {
            ends = try ConnectionData.Ends(metadataValue: value, mode: mode)
        } catch {
            guard mode == .authoring else { return nil }
            throw DecodingError.dataCorrupted(DecodingError.Context(
                codingPath: codingPath,
                debugDescription: "metadata.woodcase.connector must be {source, target}, each {path, anchor}: \(error)",
                underlyingError: error
            ))
        }
        metadata[woodcase: .connector] = nil
        var common = common
        common.metadata = metadata.typedForWriting()
        common.x = nil
        common.y = nil
        let data = ConnectionData(
            source: ends.source,
            target: ends.target,
            stroke: path.stroke,
            strokeWidth: path.strokeWidth,
            strokeLinecap: path.strokeLinecap,
            strokeLinejoin: path.strokeLinejoin,
            strokeAlignment: path.strokeAlignment
        )
        return (common, .connection(data))
    }
}
