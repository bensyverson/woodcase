//
//  PenRefExpander+Instance.swift
//  Woodcase
//

import Foundation

extension PenRefExpander {
    /// An instance cloned and patched, ready for its nested refs to expand.
    struct PreparedInstance: Friendly {
        /// The component clone, overrides on nodes the component wrote applied, ids
        /// prefixed with the instance's.
        var node: PenNode

        /// The component ids on this expansion chain, the instance's own included.
        var chainVisited: Set<String>
    }

    /// Clones the component an instance places and applies everything that must land
    /// before its nested refs expand.
    ///
    /// - Parameters:
    ///   - refNode: The `ref` node.
    ///   - refData: Its payload.
    ///   - registry: Component id → component.
    ///   - visited: The component ids already on this expansion chain.
    ///   - cache: The override-key resolvers built so far in this expansion.
    /// - Returns: The prepared clone, or `nil` for an unresolved ref or one that would
    ///   re-enter a component loop already on the chain
    ///   (``ComponentLoopIndex/closesLoop(entering:onChain:)``), which stays as written.
    static func prepareInstance(
        refNode: PenNode,
        refData: PenNode.RefData,
        registry: [String: PenNode],
        visited: Set<String>,
        cache: ResolverCache
    ) -> PreparedInstance? {
        guard !cache.loops.closesLoop(entering: refData.ref, onChain: visited),
              let resolved = resolveChain(
                  of: refData.ref, variant: refData.variant, visited: visited, loops: cache.loops,
                  lookup: { id in
                      refNode.common.x != nil && refNode.common.y != nil
                          ? registry[id]
                          : cache.component(id, in: registry)
                  }
              )
        else { return nil }
        let (resolvedComponent, chainVisited) = resolved
        let component = cache.loops.variants.canonicalizing(resolvedComponent)

        var expanded = component
        let rootOverrides = refData.rootOverrides ?? [:]
        if !rootOverrides.isEmpty {
            expanded = PenNodePatcher.patchNode(expanded, with: rootOverrides)
        }
        expanded = applyingDescendants(of: refData, to: expanded, component: component, registry: registry, cache: cache)

        expanded = prefixIDs(in: expanded, prefix: refNode.id)
        expanded.common = transferCommonProperties(from: refNode.common, to: expanded.common)
        return PreparedInstance(node: expanded, chainVisited: chainVisited)
    }

    /// An instance's `descendants` applied to its component's clone: ID paths into nested
    /// instances, slot content and variant keys, as Pen applies them. Shared by every target
    /// that draws an instance as a copy, so none keeps a second resolver.
    ///
    /// - Parameters:
    ///   - refData: The instance's payload.
    ///   - expanded: The component's clone, its root overrides already applied.
    ///   - component: The component the instance resolved to, which the keys are read against.
    ///   - registry: Component id → component.
    ///   - cache: The override-key resolvers built so far.
    /// - Returns: The patched clone, ids unprefixed.
    static func applyingDescendants(
        of refData: PenNode.RefData,
        to expanded: PenNode,
        component: PenNode,
        registry: [String: PenNode],
        cache: ResolverCache
    ) -> PenNode {
        var expanded = expanded
        let rootOverrides = refData.rootOverrides ?? [:]
        let descendants = PenVariantKeyCarrier(variant: component, loops: cache.loops)
            .carrying(refData.descendants ?? [:]) { registry[$0] }
        // Children the instance writes on its own `ref` node are its own slot
        // content, which Pen does not let its keys reach.
        expanded = applying(
            descendants, to: expanded,
            enteringRoot: rootOverrides[PenNodePatcher.childrenKey] == nil,
            loops: cache.loops, lookup: { registry[$0] }
        ) {
            cache.resolver(for: refData, component: component, registry: registry)
        }

        return droppingStaleKeysOfRepointed(
            expanded, overrides: descendants,
            resolver: { cache.resolver(for: refData, component: component, registry: registry) },
            registry: registry, cache: cache
        )
    }

    /// An instance's `descendants` applied to a clone of its component, each when the
    /// expansion needs it (``OverridePlan``).
    private static func applying(
        _ overrides: [String: PenDescendantOverride],
        to component: PenNode,
        enteringRoot: Bool,
        loops: ComponentLoopIndex,
        lookup: (String) -> PenNode?,
        resolver: () -> PenOverrideKeyResolver
    ) -> PenNode {
        // Overrides on nodes the component wrote apply before expansion, by their
        // original ids — slot content included, inside the fill that writes it. Those
        // on nodes other components wrote are handed to the nested instance their key
        // starts at, which applies them as its own.
        var expanded = component
        let plan = OverridePlan(overrides: overrides, resolver: resolver)
        if !plan.component.isEmpty {
            expanded = PenNodePatcher.applyOverrides(
                to: expanded, overrides: plan.component, enteringRoot: enteringRoot
            )
        }
        if !plan.slotContent.isEmpty {
            expanded = PenNodePatcher.applySlotContentOverrides(to: expanded, overrides: plan.slotContent)
        }
        if !plan.nested.isEmpty {
            // A key handed to an instance of a variant is carried before it is merged,
            // so that it wins over what that instance already writes on the same node.
            expanded = handDown(plan.nested, into: expanded) { nested, handed in
                guard !loops.variants.isEmpty,
                      let (drawn, _) = resolveChain(
                          of: nested.ref, variant: nested.variant, visited: [], loops: loops, lookup: lookup
                      )
                else { return handed }
                return PenVariantKeyCarrier(variant: loops.variants.canonicalizing(drawn), loops: loops)
                    .carrying(handed, lookup: lookup)
            }
        }
        return expanded
    }

    /// The component a `ref` names, following alias chains, with every link's
    /// overrides applied.
    ///
    /// A reusable component may itself be a `ref` to another ("Icon Button/Secondary"
    /// is a ref to "Button/Secondary" with overrides). The walk reaches the end of the
    /// chain first, then applies each link's overrides to the node it ends in,
    /// innermost link first so an outer link's override wins. Patching link by link as
    /// the walk goes would put an outer link's descendant overrides on the next link —
    /// a ref with no children — where they are silently lost.
    ///
    /// A variants set along the chain is entered by picking a variant
    /// (``ComponentVariantSet/variant(asking:)``).
    ///
    /// - Parameters:
    ///   - ref: The component id the instance names.
    ///   - variant: The instance's `variant`.
    ///   - registry: Component id → component.
    ///   - visited: The component ids already on this expansion chain.
    ///   - loops: The registry's component loops: a link into a loop already on the
    ///     chain is not followed, as an instance of it would not be expanded.
    /// - Returns: The resolved component and the chain's visited ids, or `nil` when the
    ///   registry holds no such component, or it is a set with no variants.
    static func resolveChain(
        of ref: String,
        variant: [String: String]? = nil,
        registry: [String: PenNode],
        visited: Set<String>,
        loops: ComponentLoopIndex
    ) -> (PenNode, Set<String>)? {
        resolveChain(of: ref, variant: variant, visited: visited, loops: loops) { registry[$0] }
    }

    /// ``resolveChain(of:variant:registry:visited:loops:)``, reading components only as
    /// the chain reaches them.
    ///
    /// - Parameters:
    ///   - ref: The component id the instance names.
    ///   - variant: The instance's `variant`.
    ///   - visited: The component ids already on this expansion chain.
    ///   - loops: The registry's component loops.
    ///   - lookup: The component an id names, with its children, or `nil`.
    /// - Returns: As ``resolveChain(of:variant:registry:visited:loops:)``.
    static func resolveChain(
        of ref: String,
        variant: [String: String]? = nil,
        visited: Set<String>,
        loops: ComponentLoopIndex,
        lookup: (String) -> PenNode?
    ) -> (PenNode, Set<String>)? {
        guard let chain = followChain(
            of: PenNode.RefData(ref: ref, variant: variant), visited: visited, loops: loops, lookup: lookup
        ) else { return nil }
        var component = chain.component
        for link in chain.links.reversed() {
            guard case let .ref(linkRef) = link.kind else { continue }
            if let rootOverrides = linkRef.rootOverrides, !rootOverrides.isEmpty {
                component = PenNodePatcher.patchNode(component, with: rootOverrides)
            }
            if let overrides = linkRef.descendants {
                if loops.variants.setOfMember[component.id] == nil {
                    component = PenNodePatcher.applyOverrides(to: component, overrides: overrides)
                } else {
                    let target = loops.variants.canonicalizing(component)
                    let carried = PenVariantKeyCarrier(variant: target, loops: loops)
                        .carrying(overrides, lookup: lookup)
                    component = applying(carried, to: target, enteringRoot: true, loops: loops, lookup: lookup) {
                        PenOverrideKeyResolver(component: target, loops: loops, lookup: lookup)
                    }
                }
            }
            component.common = transferCommonProperties(from: link.common, to: component.common)
        }
        return (component, chain.visited)
    }

    /// Walks a `ref`'s alias chain to the node the expansion clones, picking a variant
    /// wherever the chain enters a set.
    ///
    /// An instance's `variant` replaces that of every alias it goes through, until a set
    /// uses it; a variant that is itself a `ref` then asks what it writes.
    ///
    /// - Parameters:
    ///   - refData: The instance's payload.
    ///   - visited: The component ids already on the expansion chain.
    ///   - loops: The registry's component loops and variants sets.
    ///   - lookup: The component an id names, or `nil`.
    /// - Returns: The chain, or `nil` when the first component is missing or is a set
    ///   with no variants.
    static func followChain(
        of refData: PenNode.RefData,
        visited: Set<String>,
        loops: ComponentLoopIndex,
        lookup: (String) -> PenNode?
    ) -> ComponentChain? {
        var passed = visited
        func enter(_ id: String, asking requested: inout [String: String]?) -> PenNode? {
            var target = id
            if loops.variants.sets[id] != nil {
                guard let member = loops.variants.variant(of: id, asking: requested) else { return nil }
                target = member
                requested = nil
            }
            guard let node = lookup(target) else { return nil }
            passed.insert(loops.variants.vertex(of: id))
            return node
        }
        let first = loops.variants.canonical(refData)
        var requested = first.variant
        guard var component = enter(first.ref, asking: &requested) else { return nil }
        var links: [PenNode] = []
        while case let .ref(inner) = component.kind {
            let next = loops.variants.canonical(inner)
            var asked = requested ?? next.variant
            guard !loops.closesLoop(entering: next.ref, onChain: passed),
                  let found = enter(next.ref, asking: &asked)
            else { break }
            links.append(component)
            component = found
            requested = asked
        }
        return ComponentChain(component: component, links: links, visited: passed)
    }

    /// Where an alias chain ends, and what it went through.
    struct ComponentChain: Friendly {
        /// The node the expansion clones, before the links' overrides.
        var component: PenNode

        /// The alias `ref`s passed through, outermost first.
        var links: [PenNode]

        /// The component ids on the expansion chain, those passed included.
        var visited: Set<String>
    }

    /// Hands overrides on nodes other components wrote to the nested instances that
    /// hold them.
    ///
    /// Each lands in the `descendants` of an instance the component wrote — one in its
    /// tree, or in content it writes into a slot — under the key that instance takes
    /// it by, so it applies when that instance expands, before its own nested refs do:
    /// an override on a nested *instance* patches its `ref` node, exactly as the
    /// instance's own key would, and slot content it writes is expanded and prefixed
    /// with everything else. Where the instance already overrides the same key, the
    /// outer override's properties win and the inner one's others stay.
    ///
    /// - Parameters:
    ///   - overrides: Instance id → key → override, as ``OverridePlan/nested`` files
    ///     them.
    ///   - node: The instance's clone, before its ids are prefixed.
    /// - Returns: The clone with the overrides written into its nested `ref` nodes.
    static func handDown(
        _ overrides: [String: [String: PenDescendantOverride]],
        into node: PenNode,
        keyedBy translate: HandedKeys = { _, handed in handed }
    ) -> PenNode {
        var pending = overrides
        return handDown(&pending, into: node, keyedBy: translate)
    }

    /// What a nested instance takes handed overrides under, given its payload.
    typealias HandedKeys = (PenNode.RefData, [String: PenDescendantOverride]) -> [String: PenDescendantOverride]

    /// ``handDown(_:into:keyedBy:)``, taking what it places out of `pending`.
    private static func handDown(
        _ pending: inout [String: [String: PenDescendantOverride]],
        into node: PenNode,
        keyedBy translate: HandedKeys
    ) -> PenNode {
        PenTreeRewrite.rewrite(node, context: ()) { current, _ in
            guard !pending.isEmpty else { return .keep(current) }
            guard case var .ref(data) = current.kind else { return .descend(current, ()) }
            var changed = PenNodePatcher.rewritingSlotContent(of: &data) { handDown(&pending, into: $0, keyedBy: translate) }
            if let handed = pending.removeValue(forKey: current.id) {
                var descendants = data.descendants ?? [:]
                for (key, outer) in translate(data, handed) {
                    descendants[key] = merging(outer, over: descendants[key])
                }
                data.descendants = descendants
                changed = true
            }
            guard changed else { return .keep(current) }
            return .keep(PenNode(id: current.id, common: current.common, kind: .ref(data), extras: current.extras))
        } ?? node
    }

    /// An outer instance's override laid over a nested instance's own for the same key.
    static func merging(
        _ outer: PenDescendantOverride,
        over inner: PenDescendantOverride?
    ) -> PenDescendantOverride {
        guard let inner, !outer.isObjectReplacement else { return outer }
        var properties = inner.properties.merging(outer.properties) { _, new in new }
        // Metadata is laid over per entry, so the outer override of one key keeps the
        // inner instance's others.
        let metadataKey = NodePropertyCodec.rawKey(for: NodePropertyCodec.metadataPath)
        if let under = inner.properties[metadataKey], let over = outer.properties[metadataKey] {
            properties[metadataKey] = PenMetadata.combining(over, over: under)
        }
        return PenDescendantOverride(properties: properties)
    }
}
