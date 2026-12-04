//
//  PenRefExpander+RepointedKeys.swift
//  Woodcase
//

import Foundation

extension PenRefExpander {
    /// A clone of a component with the stale keys of its repointed nested instances
    /// dropped.
    ///
    /// An override that repoints a nested `ref` leaves the other keys the `ref` carries
    /// as they were. A key naming a node the new component does not have drew nothing
    /// before the repoint and would sit dead in a detach's copy, which writes the nested
    /// `ref` as it stands (``expandInstanceLevel(refNode:registry:cache:expandingNestedInstancesOf:)``).
    /// Keys the new component does have are kept: they still draw.
    ///
    /// - Parameters:
    ///   - expanded: The clone, overrides applied, ids not yet prefixed.
    ///   - overrides: The instance's `descendants`.
    ///   - resolver: The keys of the component the clone is of, read only when an override repoints.
    ///   - registry: Component id → component.
    ///   - cache: The run's resolvers and component loops.
    /// - Returns: The clone, unchanged when it repoints no nested `ref`.
    static func droppingStaleKeysOfRepointed(
        _ expanded: PenNode,
        overrides: [String: PenDescendantOverride],
        resolver: () -> PenOverrideKeyResolver,
        registry: [String: PenNode],
        cache: ResolverCache
    ) -> PenNode {
        let repointed = Set(overrides.compactMap { key, override -> String? in
            guard !override.isObjectReplacement,
                  override.properties[PenNodePatcher.refKey] != nil,
                  let path = resolver().path(forKey: key), !path.contains(NodeAddress.separator)
            else { return nil }
            return path
        })
        guard !repointed.isEmpty else { return expanded }
        return PenTreeRewrite.rewrite(expanded, context: ()) { node, _ in
            guard repointed.contains(node.id), case var .ref(data) = node.kind, let held = data.descendants, !held.isEmpty,
                  let (placed, _) = resolveChain(
                      of: data.ref, variant: data.variant, visited: [], loops: cache.loops, lookup: { registry[$0] }
                  )
            else { return .descend(node, ()) }
            let keys = cache.resolver(for: data, component: placed, registry: registry)
            let map = held.mapValues(\.properties)
            data.descendants = held.filter { keys.applies($0.key, among: map) }
            if data.descendants?.isEmpty == true {
                data.descendants = nil
            }
            return .descend(PenNode(id: node.id, common: node.common, kind: .ref(data), extras: node.extras), ())
        } ?? expanded
    }
}
