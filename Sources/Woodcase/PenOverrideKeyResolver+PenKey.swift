//
//  PenOverrideKeyResolver+PenKey.swift
//  Woodcase
//

import Foundation

extension PenOverrideKeyResolver {
    /// The key Pen keeps for the node at an expansion path.
    ///
    /// An expansion path is every instance id down to a node, then its id — how an
    /// address names it. Pen's key starts later: at the last step the component itself
    /// wrote, which a node written into a nested instance's slot is, however deep it sits.
    /// A step after the first is one the component wrote only when it is among the
    /// content written within the last such step: a nested component may repeat an id
    /// the component uses elsewhere.
    ///
    /// - Parameters:
    ///   - path: The path below the instance, steps joined by `/`.
    ///   - component: The component root the instance places, with its children.
    /// - Returns: The path from that step on; `path` itself when it is already Pen's key.
    static func penKey(forPath path: String, in component: PenNode) -> String {
        let steps = path.split(separator: "/", omittingEmptySubsequences: false)
        guard steps.count > 1, var last = node(String(steps[0]), writtenWithin: component) else { return path }
        var start = 0
        for index in steps.indices.dropFirst() {
            let id = String(steps[index])
            guard let found = nodes(writtenInto: last).lazy.compactMap({ node(id, writtenWithin: $0) }).first
            else { continue }
            last = found
            start = index
        }
        return steps[start...].joined(separator: "/")
    }

    /// The node with an id among a node and everything written within it.
    private static func node(_ id: String, writtenWithin root: PenNode) -> PenNode? {
        var pending = [root]
        while let next = pending.popLast() {
            if next.id == id {
                return next
            }
            pending += nodes(writtenInto: next).reversed()
        }
        return nil
    }

    /// The nodes a node's own JSON writes directly below it: its children, and for a
    /// `ref` the slot fills and replacements of its `descendants` and its own
    /// `children`.
    private static func nodes(writtenInto node: PenNode) -> [PenNode] {
        var result = node.kind.inlineChildren
        guard case let .ref(data) = node.kind else { return result }
        for (_, override) in (data.descendants ?? [:]).sorted(by: { $0.key < $1.key }) {
            if override.isObjectReplacement {
                let replacement = PenNodePatcher.decoded(PenNode.self, from: .dictionary(override.properties))
                result += replacement.map { [$0] } ?? []
            } else if let children = override.properties[PenNodePatcher.childrenKey] {
                result += PenNodePatcher.decoded([PenNode].self, from: children) ?? []
            }
        }
        if let children = data.rootOverrides?[PenNodePatcher.childrenKey] {
            result += PenNodePatcher.decoded([PenNode].self, from: children) ?? []
        }
        return result
    }
}
