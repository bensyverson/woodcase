//
//  PenNode+NativeStrokeDash.swift
//  Woodcase
//

import Foundation

/// Where a node's dash is written back.
///
/// Woodcase holds a dash in `metadata.woodcase.strokeDash` and draws it from there.
/// Format 2.26 also has `strokeDash` on the node itself, which Pen draws and the
/// metadata key it does not, so a node whose file wrote the native key gets it back
/// there. ``PenNode/extras`` remembers that the file did: it is the one per-node store
/// that every copy, patch and replica of a node already carries. The extra is a mark, the
/// same whatever the dash: a value kept there would go stale at the next edit, and a
/// merge would read that as a change of its own. A write that removes the dash removes the
/// mark with it, so the node in memory is the one its file reads back as; the write's
/// inverse restores both.
extension PenNode {
    /// Whether the node writes `strokeDash` itself: on the node object, or, for a `ref`,
    /// among its root overrides.
    var writesNativeDash: Bool {
        if case let .ref(data) = kind {
            return data.rootOverrides?[NodePropertyCodec.nativeDashField] != nil
        }
        return extras[NodePropertyCodec.nativeDashField] != nil
    }

    /// Whether an extra is that mark: the one key a type claims that is also an extra of
    /// its nodes, so a diff, a merge or a detach writes it as `extras.strokeDash`.
    ///
    /// - Parameters:
    ///   - key: The extra's raw key.
    ///   - type: The node's modeled type.
    static func marksNativeStrokeDash(_ key: String, on type: NodeType) -> Bool {
        let dash = PenMetadata.WoodcaseKey.strokeDash
        return key == dash.naturalField && dash.naturalPathTypes.contains(type)
    }

    /// Records in `extras` that the node object writes `strokeDash` itself.
    ///
    /// - Parameters:
    ///   - extras: The node's extras, which gain the key.
    ///   - type: The node's modeled type. A `ref`'s top-level key is a root override.
    ///   - decoder: The decoder positioned at the node object.
    /// - Throws: `DecodingError` if the value cannot be read.
    static func recordNativeStrokeDash(in extras: inout PenExtras, of type: NodeType, from decoder: Decoder) throws {
        let key = PenMetadata.WoodcaseKey.strokeDash
        guard let field = key.naturalField, marksNativeStrokeDash(field, on: type) else { return }
        let codingKey = DynamicCodingKey(stringValue: field)
        let container = try decoder.container(keyedBy: DynamicCodingKey.self)
        guard container.contains(codingKey) else { return }
        extras.values[field] = .bool(true)
    }

    /// The property path of the mark, `extras.strokeDash`.
    static var strokeDashMarkPath: String {
        NodePropertyCodec.extrasPrefix + NodePropertyCodec.nativeDashField
    }

    /// This node as a write that made it from `old` leaves it: without the mark, when the
    /// write took away the dash it marks.
    ///
    /// - Parameter old: The node before the write.
    func droppingRemovedStrokeDashMark(since old: PenNode) -> PenNode {
        let key = PenMetadata.WoodcaseKey.strokeDash
        let field = NodePropertyCodec.nativeDashField
        guard old.extras[field] != nil, old.common.metadata?[woodcase: key] != nil,
              common.metadata?[woodcase: key] == nil
        else { return self }
        var dropped = self
        dropped.extras.values[field] = nil
        return dropped
    }

    /// The shared properties and extras to encode: for a node whose file wrote the
    /// native key, the dash it holds now moves from metadata back to that key.
    ///
    /// - Returns: Both, unchanged for any other node.
    func spellingStrokeDash() -> (common: PenNodeCommon, extras: PenExtras) {
        let key = PenMetadata.WoodcaseKey.strokeDash
        guard let field = key.naturalField, extras.values[field] != nil else { return (common, extras) }
        var common = common
        var extras = extras
        extras.values[field] = common.metadata?[woodcase: key]
        if var metadata = common.metadata {
            metadata[woodcase: key] = nil
            common.metadata = metadata.typedForWriting()
        }
        return (common, extras)
    }
}
