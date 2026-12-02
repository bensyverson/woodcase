//
//  PenNodePatcher+SlotContent.swift
//  Woodcase
//

import Foundation

public extension PenNodePatcher {
    /// Applies overrides to the nodes a component writes into its nested instances'
    /// slots.
    ///
    /// Slot content is not in the component's tree: it is a `children` value — in a
    /// `descendants` entry on a nested `ref`, or on the `ref` node itself, which fills
    /// its component's root — and it becomes nodes only when that ref expands. Pen lets
    /// the outer instance name such a node by its bare id, so the override is written
    /// into the slot content itself, before the nested ref expands — which is also what
    /// lets it change a nested `ref` the component wrote there.
    /// The walk follows slot content into the slots of the refs it holds in turn.
    ///
    /// - Parameters:
    ///   - node: The component tree, before its nested refs expand.
    ///   - overrides: Node id → override, for nodes written as slot content.
    /// - Returns: The tree with the slot content patched.
    static func applySlotContentOverrides(
        to node: PenNode,
        overrides: [String: PenDescendantOverride]
    ) -> PenNode {
        PenTreeRewrite.rewrite(node, context: ()) { current, _ in
            guard case var .ref(data) = current.kind else { return .descend(current, ()) }
            let changed = rewritingSlotContent(of: &data) { child in
                applySlotContentOverrides(to: applyOverrides(to: child, overrides: overrides), overrides: overrides)
            }
            guard changed else { return .keep(current) }
            return .keep(PenNode(id: current.id, common: current.common, kind: .ref(data), extras: current.extras))
        } ?? node
    }
}

extension PenNodePatcher {
    /// Rewrites each node a `ref` writes into slots: the `children` of its
    /// `descendants` entries, and its own.
    ///
    /// - Parameters:
    ///   - data: The ref's payload, rewritten in place.
    ///   - transform: Answers each written node's replacement.
    /// - Returns: Whether anything changed.
    static func rewritingSlotContent(of data: inout PenNode.RefData, _ transform: (PenNode) -> PenNode) -> Bool {
        var changed = false
        if let descendants = data.descendants {
            data.descendants = descendants.mapValues { entry in
                var patched = entry
                if let properties = rewritingChildren(of: entry.properties, transform) {
                    patched.properties = properties
                    changed = true
                }
                return patched
            }
        }
        if let root = data.rootOverrides, let properties = rewritingChildren(of: root, transform) {
            data.rootOverrides = properties
            changed = true
        }
        return changed
    }

    /// Properties that may write slot content — a `descendants` entry, or a `ref`
    /// node's own root overrides — with that content rewritten, or `nil` when they
    /// write none or nothing changes.
    private static func rewritingChildren(
        of properties: [String: AnyCodable],
        _ transform: (PenNode) -> PenNode
    ) -> [String: AnyCodable]? {
        guard let value = properties[childrenKey],
              let children = decoded([PenNode].self, from: value)
        else { return nil }

        let patched = children.map(transform)
        guard patched != children,
              let encoded = try? JSONEncoder().encode(patched),
              let rewritten = try? JSONDecoder().decode(AnyCodable.self, from: encoded)
        else { return nil }
        var result = properties
        result[childrenKey] = rewritten
        return result
    }
}
