//
//  PenStrokeDash+VariantSet.swift
//  Woodcase
//

import Foundation

/// The dashes of a variants set (``PenNode/variantSetTypeName``), which Woodcase keeps as
/// written and never interprets: its nodes hold a dash natively from the parse on, so the
/// set is held as every write of it has it. Only objects with a metadata dash change.
extension PenStrokeDash {
    /// A variants set's properties with every metadata dash its nodes hold, and their
    /// `ref`s' overrides, moved to the native `strokeDash`.
    ///
    /// - Parameter properties: The set's own properties, its `children` among them.
    /// - Returns: The properties, upgraded.
    static func upgraded(inVariantSet properties: [String: AnyCodable]) -> [String: AnyCodable] {
        mappingChildren(of: properties, upgraded(node:))
    }

    /// A node object upgraded, its subtree with it.
    private static func upgraded(node object: [String: AnyCodable]) -> [String: AnyCodable] {
        var result = mappingChildren(of: object, upgraded(node:))
        guard case let .string(typeName)? = object[PenDescendantOverride.typeKey],
              let type = PenNode.NodeType(rawValue: typeName)
        else { return result }
        if type == .ref {
            result = mappingDescendants(of: result) { entry in
                guard entry[PenDescendantOverride.typeKey] == nil else { return upgraded(node: entry) }
                return upgradedDash(of: mappingChildren(of: entry, upgraded(node:)), emptyForNull: true)
            }
        }
        guard type == .ref || dashes(type) else { return result }
        return upgradedDash(of: result, emptyForNull: type == .ref)
    }

    /// One object's metadata dash moved to the native key, or, beside a native one, which
    /// is the one drawn, kept as the shadowed dash when it differs.
    private static func upgradedDash(
        of object: [String: AnyCodable], emptyForNull: Bool
    ) -> [String: AnyCodable] {
        guard let native = object[nativeKey] else { return movingToNative(object, emptyForNull: emptyForNull) }
        var metadata = woodcaseObject(object[metadataKey])
        let key = PenMetadata.WoodcaseKey.strokeDash.rawValue
        guard metadata.keys[key] != nil else { return object }
        keepShadowed(in: &metadata.keys, own: metadata.object, under: native)
        metadata.keys[key] = nil
        var result = object
        result[metadataKey] = metadata.value
        return result
    }
}
