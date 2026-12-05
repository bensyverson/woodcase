//
//  PenNode+StoredForm.swift
//  Woodcase
//

import Foundation

extension PenNode {
    /// This node, its children aside, as Woodcase holds it, which is as reading the file a
    /// write of it makes gives it back: a Woodcase-owned key among a `ref`'s root overrides
    /// is on the ref's metadata, where it replaces the value held, no `null` dash is left
    /// on the node, in its overrides or in the nodes it writes, and a connection, or one
    /// an override holds, is in the form decoding gives (``connectionCommon(_:)``).
    ///
    /// Parsing does the same as it decodes; this is for a node an edit builds.
    ///
    /// - Returns: The node as stored.
    func inStoredForm() -> PenNode {
        var node = self
        if case let .ref(data) = kind {
            var moved = Self.movingRootNaturalKeys(common, data)
            moved.data.descendants = moved.data.descendants?.mapValues {
                PenDescendantOverride(properties: PenConnectorOverrideNodes.reading(
                    NodePropertyCodec.foldingNaturalOverrideKeys($0.properties).properties
                ))
            }
            node.common = moved.common
            node.kind = .ref(moved.data)
        }
        if case .connection = kind {
            node.common = Self.connectionCommon(node.common)
        }
        if let type = kind.nodeType {
            node.common = Self.canonicalizingNullDash(node.common, of: type)
        }
        return node
    }

    /// This node with its kind replaced, as Woodcase holds the result: what a kind write
    /// stores, in the kind and in the metadata a dash among a ref's overrides moves to.
    ///
    /// - Parameter kind: The kind written.
    /// - Returns: The node as stored.
    func storing(kind: Kind) -> PenNode {
        var node = self
        node.kind = kind.withEmptyChildren()
        return node.inStoredForm()
    }

    /// This node with its shared properties replaced, as Woodcase holds the result: what a
    /// shared-property write stores.
    ///
    /// - Parameter common: The shared properties written.
    /// - Returns: The node as stored.
    func storing(common: PenNodeCommon) -> PenNode {
        var node = self
        node.common = common
        return node.inStoredForm()
    }

    /// A node's shared properties with a `null` metadata dash in the form its file reads
    /// back as: the empty, solid list on a `ref`, where it clears the component's dash, and
    /// no key on a type that dashes. A type that takes no dash keeps what it holds.
    ///
    /// - Parameters:
    ///   - common: The shared properties.
    ///   - type: The node's type.
    /// - Returns: The shared properties as stored.
    static func canonicalizingNullDash(_ common: PenNodeCommon, of type: NodeType) -> PenNodeCommon {
        guard type == .ref || PenStrokeDash.dashes(type),
              var metadata = common.metadata, metadata[woodcase: .strokeDash] == .null
        else { return common }
        metadata[woodcase: .strokeDash] = type == .ref ? .array([]) : Optional.none
        var result = common
        result.metadata = metadata.typedForWriting()
        return result
    }
}
