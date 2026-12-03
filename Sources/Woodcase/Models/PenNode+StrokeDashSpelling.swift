//
//  PenNode+StrokeDashSpelling.swift
//  Woodcase
//

import Foundation

extension PenNode {
    /// Whether ``spellingStrokeDash()`` could change the node: one that holds a metadata
    /// dash, or a `ref`, whose overrides may.
    var mayNeedStrokeDashSpelling: Bool {
        if case .ref = kind {
            return true
        }
        return common.metadata?[woodcase: .strokeDash] != nil
    }

    /// This node, its children aside, as a file writes it: its metadata dash in the native
    /// key — a `ref`'s among its root overrides — and so every dash its overrides write.
    ///
    /// - Returns: The node, for encoding.
    func spellingStrokeDash() -> PenNode {
        guard mayNeedStrokeDashSpelling else { return self }
        var node = self
        if case var .ref(data) = kind {
            data.descendants = data.descendants?.mapValues {
                PenDescendantOverride(properties: PenStrokeDash.native(inOverride: $0.properties))
            }
            data.rootOverrides = data.rootOverrides.map(PenStrokeDash.native(inChildrenOf:))
            if let value = takeStrokeDash(from: &node.common) {
                var overrides = data.rootOverrides ?? [:]
                overrides[PenStrokeDash.nativeKey] = value == .null ? .array([]) : value
                data.rootOverrides = overrides
            }
            node.kind = .ref(data)
        } else if let type = NodeType(rawValue: kind.typeName), PenStrokeDash.dashes(type),
                  let value = takeStrokeDash(from: &node.common), value != .null
        {
            node.extras.values[PenStrokeDash.nativeKey] = value
        }
        return node
    }

    /// Removes the metadata dash the native key can say, returning it; `nil`, with nothing
    /// removed, for none.
    private func takeStrokeDash(from common: inout PenNodeCommon) -> AnyCodable? {
        guard var metadata = common.metadata, let value = metadata[woodcase: .strokeDash],
              value == .null || PenStrokeDash.hasNativeSpelling(value)
        else { return nil }
        metadata[woodcase: .strokeDash] = nil
        common.metadata = metadata.typedForWriting()
        return value
    }
}
