//
//  PenRefExpander+OverridePlan.swift
//  Woodcase
//

import Foundation

extension PenRefExpander {
    /// One instance's descendant overrides, sorted by when the expansion applies them.
    ///
    /// Each key is resolved with ``PenOverrideKeyResolver`` — the one key Pen keeps for
    /// a node — and filed by where that node sits. A key the resolver cannot place is
    /// dropped, as Pen drops it, with one exception it cannot judge: a path through a
    /// nested `ref` the instance itself repoints by writing its `ref` is handed to that
    /// ref — the resolver reads the ref as authored, so it cannot see the component the
    /// instance put there. See `project/2026-12-02-slot-override-keys-0.3.22.md`.
    struct OverridePlan: Friendly {
        /// Overrides on the component's own tree, by node id: applied before expansion.
        var component: [String: PenDescendantOverride] = [:]

        /// Overrides on slot content the component wrote, by node id: applied inside
        /// the slot fills before the nested instances expand.
        var slotContent: [String: PenDescendantOverride] = [:]

        /// Overrides on nodes other components wrote: by the id of the nested instance
        /// each is handed to, then by the key that instance takes it under.
        var nested: [String: [String: PenDescendantOverride]] = [:]

        /// Files an instance's overrides.
        ///
        /// - Parameters:
        ///   - overrides: The instance's `descendants` map.
        ///   - resolver: Builds the resolver for the instance's component; called at
        ///     most once, and only when there is a key to resolve.
        init(
            overrides: [String: PenDescendantOverride],
            resolver: () -> PenOverrideKeyResolver
        ) {
            guard !overrides.isEmpty else { return }
            let resolver = resolver()

            var unresolved: [(key: String, override: PenDescendantOverride)] = []
            for (key, override) in overrides.sorted(by: { $0.key < $1.key }) {
                guard let target = resolver.target(of: key) else {
                    unresolved.append((key, override))
                    continue
                }
                switch target.site {
                case .component: component[key] = override
                case .slotContent: slotContent[key] = override
                case .nested:
                    guard let handOff = resolver.handOff(of: key) else { continue }
                    nested[handOff.instanceID, default: [:]][handOff.key] = override
                }
            }
            // Filed last: where a repointed path and a key of the component repointed
            // away from reach one entry, the path names what is drawn.
            for (key, override) in unresolved {
                fileRepointed(override, under: key, among: overrides)
            }
        }

        /// Files a path into a nested `ref` the instance repoints, and nothing else.
        private mutating func fileRepointed(
            _ override: PenDescendantOverride,
            under key: String,
            among overrides: [String: PenDescendantOverride]
        ) {
            let steps = key.split(separator: "/", maxSplits: 1).map(String.init)
            guard steps.count == 2, let repoint = overrides[steps[0]], !repoint.isObjectReplacement,
                  repoint.properties[PenNodePatcher.refKey] != nil
            else { return }
            nested[steps[0], default: [:]][steps[1]] = override
        }
    }

    /// The resolvers built during one expansion, by the component id a `ref` names.
    ///
    /// Every instance of a component resolves its keys against the same placement, so
    /// it is built once per expansion rather than once per instance.
    final class ResolverCache {
        /// Component id → its resolver.
        private var resolvers: [String: PenOverrideKeyResolver] = [:]

        /// The component loops of the registry this expansion reads, which decide
        /// where it stops.
        let loops: ComponentLoopIndex

        /// Creates an empty cache.
        ///
        /// - Parameter loops: The component loops of the registry the expansion reads.
        init(loops: ComponentLoopIndex) {
            self.loops = loops
        }

        /// The resolver for a component, built on first use.
        ///
        /// - Parameters:
        ///   - ref: The component id the instance's `ref` names.
        ///   - component: The component root the instance clones.
        ///   - registry: Component id → component.
        /// - Returns: The resolver.
        func resolver(
            for ref: String,
            component: PenNode,
            registry: [String: PenNode]
        ) -> PenOverrideKeyResolver {
            if let cached = resolvers[ref] {
                return cached
            }
            let built = PenOverrideKeyResolver(component: component, registry: registry, loops: loops)
            resolvers[ref] = built
            return built
        }
    }
}
