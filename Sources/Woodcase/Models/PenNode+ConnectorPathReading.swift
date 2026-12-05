//
//  PenNode+ConnectorPathReading.swift
//  Woodcase
//

import Foundation

extension PenNode {
    /// What reading a connector path gives: the connection's shared properties and kind,
    /// and the extras the path carried for it.
    typealias StoredConnection = (common: PenNodeCommon, kind: Kind, extras: PenExtras)

    /// The connection a `path` carrying ``PenMetadata/WoodcaseKey/connector`` stores, or
    /// `nil` for any other path.
    ///
    /// A file stores each connection as such a path (``storedAsConnectorPath(along:keeping:)``),
    /// so reading one gives the connection back: its ends from the key, its stroke keys
    /// from the path — a restyle in Pen is kept — and, as the connection's extras, the
    /// path's fill, fill rule and effect (``ConnectorPathKeys/drawnOnPath``) and whatever
    /// the key keeps under ``ConnectorPathKeys/extrasKey``. Any other key of the connector
    /// object stays in the connection's metadata. What the path holds of the route —
    /// `x`, `y`, the size, the geometry, the view box — is the line Woodcase or Pen last
    /// drew, which the next write routes over or keeps (``PenConnectorRoutes``), so it is
    /// left out, and a connection written and read back is the connection written.
    ///
    /// - Parameters:
    ///   - path: The path's payload.
    ///   - common: The path's shared properties.
    ///   - decoder: The path object's decoder: the drawn keys are read from it as written.
    /// - Returns: The connection, or `nil`.
    /// - Throws: `DecodingError` for an authored key that is not two ends. From a file, a
    ///   key that is not two ends, each with a path and a known anchor, leaves an ordinary
    ///   path, drawn as it is.
    static func connection(
        storedIn path: PathData,
        common: PenNodeCommon,
        decoder: Decoder
    ) throws -> StoredConnection? {
        guard var metadata = common.metadata, let value = metadata[woodcase: .connector] else { return nil }
        let mode = PenDecodingMode.of(decoder)
        let ends: ConnectionData.Ends
        do {
            ends = try ConnectionData.Ends(metadataValue: value, mode: mode)
        } catch {
            guard mode == .authoring else { return nil }
            throw DecodingError.dataCorrupted(DecodingError.Context(
                codingPath: decoder.codingPath,
                debugDescription: "metadata.woodcase.connector must be {source, target}, each {path, anchor}: \(error)",
                underlyingError: error
            ))
        }
        var extras: [String: AnyCodable] = [:]
        var others: [String: AnyCodable] = [:]
        if case let .dictionary(object) = value {
            for (key, item) in object where !ConnectorPathKeys.endKeys.contains(key) {
                if key == ConnectorPathKeys.extrasKey, case let .dictionary(kept) = item {
                    extras.merge(kept) { first, _ in first }
                } else {
                    others[key] = item
                }
            }
        }
        metadata[woodcase: .connector] = others.isEmpty ? nil : .dictionary(others)
        let container = try decoder.container(keyedBy: DynamicCodingKey.self)
        for key in ConnectorPathKeys.drawnOnPath {
            if let drawn = try container.decodeIfPresent(AnyCodable.self, forKey: DynamicCodingKey(stringValue: key)) {
                extras[key] = drawn
            }
        }
        var common = common
        common.metadata = metadata
        let data = ConnectionData(
            source: ends.source,
            target: ends.target,
            stroke: path.stroke,
            strokeWidth: path.strokeWidth,
            strokeLinecap: path.strokeLinecap,
            strokeLinejoin: path.strokeLinejoin,
            strokeAlignment: path.strokeAlignment
        )
        return (connectionCommon(common), .connection(data), PenExtras(extras))
    }
}
