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
    ///
    /// - Parameters:
    ///   - path: The path below the instance, steps joined by `/`.
    ///   - component: The component root the instance places, with its children.
    /// - Returns: The path from that step on; `path` itself when it is already Pen's key.
    static func penKey(forPath path: String, in component: PenNode) -> String {
        let steps = path.split(separator: "/", omittingEmptySubsequences: false)
        guard steps.count > 1 else { return path }
        let written = idsWritten(by: component)
        guard let start = steps.indices.last(where: { written.contains(String(steps[$0])) }) else { return path }
        return steps[start...].joined(separator: "/")
    }

    /// The ids of every node a component's own JSON writes: its tree, and the content it
    /// writes into nested instances — slot fills, replacements, and a `ref` node's own
    /// `children` — at any depth.
    static func idsWritten(by component: PenNode) -> Set<String> {
        var result: Set<String> = []
        var pending = [component]
        while let node = pending.popLast() {
            result.insert(node.id)
            pending += node.kind.inlineChildren
            guard case let .ref(data) = node.kind else { continue }
            for override in (data.descendants ?? [:]).values {
                if override.isObjectReplacement {
                    let replacement = PenNodePatcher.decoded(PenNode.self, from: .dictionary(override.properties))
                    pending += replacement.map { [$0] } ?? []
                } else if let children = override.properties[PenNodePatcher.childrenKey] {
                    pending += PenNodePatcher.decoded([PenNode].self, from: children) ?? []
                }
            }
            if let children = data.rootOverrides?[PenNodePatcher.childrenKey] {
                pending += PenNodePatcher.decoded([PenNode].self, from: children) ?? []
            }
        }
        return result
    }
}
