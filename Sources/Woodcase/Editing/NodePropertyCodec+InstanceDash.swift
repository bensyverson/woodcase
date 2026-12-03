//
//  NodePropertyCodec+InstanceDash.swift
//  Woodcase
//

import Foundation

/// Where an instance's dash lives.
///
/// Format 2.26 has `strokeDash` of its own, which Pen keeps and draws on a `ref` and in
/// its overrides, while it strips an override's metadata. So a holder — a `ref`'s root
/// overrides, or one `descendants` entry — that writes the native key keeps its dash
/// there, and every other holder keeps it in `metadata.woodcase.strokeDash` as before.
extension NodePropertyCodec {
    /// The raw key of a dash written natively.
    static let nativeDashField = "strokeDash"

    /// A caller's override of a dash, spelled for where its holder keeps one.
    ///
    /// A caller names the dash `strokeDash` or `kind.strokeDash`, one property. In the
    /// operation this returns, the raw key means the native dash and the natural path
    /// the metadata one: a native holder writes and unsets the raw key and drops any
    /// metadata dash beside it; any other holder takes the natural path.
    ///
    /// - Parameters:
    ///   - properties: The keys the caller writes, raw-keyed.
    ///   - unset: The keys the caller removes, raw-keyed.
    ///   - isNative: Whether the holder writes the native key.
    ///   - holdsMetadataDash: Whether the holder's metadata keeps a dash too.
    ///   - nullUnsets: Whether a null removes the native key, as on a `ref`'s root;
    ///     elsewhere it is written as the empty list, which draws solid.
    /// - Returns: The write; unchanged when it names no dash.
    static func routingDash(
        _ properties: [String: AnyCodable], unset: [String],
        isNative: Bool, holdsMetadataDash: Bool, nullUnsets: Bool
    ) -> (properties: [String: AnyCodable], unset: [String]) {
        let field = nativeDashField
        let path = PenMetadata.WoodcaseKey.strokeDash.propertyPath
        var properties = properties
        var unset = unset
        let value = properties[field]
        let removes = unset.contains(field)
        guard value != nil || removes else { return (properties, unset) }
        guard isNative else {
            properties[path] = properties.removeValue(forKey: field)
            unset = unset.map { $0 == field ? path : $0 }
            return (properties, unset)
        }
        if value == .null {
            if nullUnsets {
                properties[field] = nil
                unset.append(field)
            } else {
                properties[field] = .array([])
            }
        }
        if holdsMetadataDash {
            unset.append(path)
        }
        return (properties, unset)
    }

    /// Whether a metadata value keeps a dash under `woodcase`.
    static func holdsDash(_ metadata: AnyCodable?) -> Bool {
        guard case let .dictionary(object)? = metadata else { return false }
        return PenMetadata(object: object)[woodcase: .strokeDash] != nil
    }

    /// Refuses a native dash value a set would refuse.
    ///
    /// - Parameters:
    ///   - properties: The override being written.
    ///   - node: The node it patches, if the document can say.
    ///   - nodeID: The address, for the refusal.
    /// - Throws: ``EditingError`` for a value that is no list of lengths.
    static func checkNativeDash(_ properties: [String: AnyCodable], on node: PenNode?, nodeID: String) throws {
        guard let value = properties[nativeDashField] else { return }
        try checkAuthoredOverrideMetadata(
            .dictionary([
                "type": .string(PenMetadata.woodcaseType),
                PenMetadata.woodcaseNamespace: .dictionary([PenMetadata.WoodcaseKey.strokeDash.rawValue: value]),
            ]),
            on: node, nodeID: nodeID
        )
    }
}
