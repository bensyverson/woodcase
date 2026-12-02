//
//  PenOverrideKeyResolver+Builder.swift
//  Woodcase
//

import Foundation

extension PenOverrideKeyResolver {
    /// Children a `descendants` entry writes into a node, and the scope that wrote them.
    struct Fill: Friendly {
        /// The nodes, as written.
        var children: [PenNode]

        /// The scope whose JSON holds the entry.
        var writer: Int
    }

    /// Walks a component the way ``PenRefExpander`` expands it, recording each node's
    /// key and who wrote it, without building the expansion itself.
    struct Builder: Friendly {
        /// Component id → component.
        let registry: [String: PenNode]

        /// The registry's component loops, which stop the walk where they stop the
        /// expansion.
        let loops: ComponentLoopIndex

        /// The nodes placed so far, by Pen's key.
        var entries: [String: Entry] = [:]

        /// The next unused scope number.
        private var nextScope = PenOverrideKeyResolver.componentScope + 1

        /// Creates a builder over a registry.
        ///
        /// - Parameters:
        ///   - registry: Component id → component.
        ///   - loops: The registry's component loops.
        init(registry: [String: PenNode], loops: ComponentLoopIndex) {
            self.registry = registry
            self.loops = loops
        }

        /// One node still to place.
        private struct Work: Friendly {
            /// The node.
            var node: PenNode

            /// Where it is placed.
            var placement: Placement
        }

        /// The instance holding a node: the innermost one around it.
        private struct Holder: Friendly {
            /// The key Pen keeps for it.
            var key: String

            /// The id of the instance its key starts at, which the component wrote.
            var outermostID: String

            /// The scope `outermostID`'s component tree is placed in.
            var outermostScope: Int

            /// The holder's key in the outermost instance's map; `nil` when the holder
            /// is that instance.
            var innerKey: String?
        }

        /// Where a node is placed, and what reaches it from above.
        private struct Placement: Friendly {
            /// The instance holding the node, or `nil` in the component's own tree.
            var holder: Holder?

            /// The scope that wrote the node.
            var writer: Int

            /// The scope whose expansion the node sits in.
            var placement: Int

            /// Slot fills reaching this placement, keyed by path within it.
            var fills: [String: Fill]

            /// The component ids on this chain, so a cycle stops.
            var visited: Set<String>
        }

        /// Places a component's tree, as the component itself wrote it. The root is not
        /// placed: no key names it.
        ///
        /// The walk keeps its pending nodes in an array rather than on the call stack:
        /// it follows every nested instance to the bottom, so it is as deep as the whole
        /// expansion, and a debug build's frames would overflow a task's stack.
        ///
        /// - Parameter component: The component root, with its children.
        mutating func placeRoot(_ component: PenNode) {
            let scope = PenOverrideKeyResolver.componentScope
            let placement = Placement(writer: scope, placement: scope, fills: [:], visited: [component.id])
            var work = component.kind.inlineChildren.reversed().map { Work(node: $0, placement: placement) }
            while let next = work.popLast() {
                let entry = entry(for: next.node, next.placement)
                work += below(next.node, as: entry, next.placement).reversed()
                if entries[entry.key] == nil {
                    entries[entry.key] = entry
                }
            }
        }

        /// A node's key, and where it is handed when another component wrote it.
        private func entry(for node: PenNode, _ placement: Placement) -> Entry {
            var entry = Entry(
                id: node.id, key: node.id, handOff: nil,
                writer: placement.writer, placement: placement.placement
            )
            guard placement.writer != PenOverrideKeyResolver.componentScope, let holder = placement.holder
            else { return entry }
            entry.key = holder.key + "/" + node.id
            // The outermost instance's component writes bare ids in its own map.
            let inner = placement.writer == holder.outermostScope
                ? node.id
                : (holder.innerKey.map { $0 + "/" } ?? "") + node.id
            entry.handOff = HandOff(instanceID: holder.outermostID, key: inner)
            return entry
        }

        /// The nodes the expansion puts directly below one placed node.
        ///
        /// For an instance, those are the children of the component it clones, with
        /// the slots it and any outer instance fill; the instance's own `descendants`
        /// — and `children` written on the `ref` node, which fill its component's root —
        /// are slot content written by the instance's writer, and a fill reaching it
        /// from outside (`id/…`) wins over one it writes, as the expander applies the
        /// outer key after the inner one. For any other node, its fill or its children.
        private mutating func below(_ node: PenNode, as entry: Entry, _ placement: Placement) -> [Work] {
            guard case let .ref(data) = node.kind else {
                let fill = placement.fills[node.id]
                var inner = placement
                inner.writer = fill?.writer ?? placement.writer
                return (fill?.children ?? node.kind.inlineChildren).map { Work(node: $0, placement: inner) }
            }
            guard let component = component(named: data.ref, visited: placement.visited) else { return [] }
            let scope = nextScope
            nextScope += 1

            var inner: [String: Fill] = [:]
            for (key, override) in data.descendants ?? [:] {
                if let children = Self.children(of: override) {
                    inner[key] = Fill(children: children, writer: placement.writer)
                }
            }
            let marker = node.id + "/"
            for (key, fill) in placement.fills where key.hasPrefix(marker) {
                inner[String(key.dropFirst(marker.count))] = fill
            }

            // The root's children can be replaced three ways, in the order the expander
            // lets each win: an entry keyed by the root's own id, then `children` an
            // outer override writes onto the ref node, then the ref node's own.
            let fill = inner[component.id]
                ?? placement.fills[node.id]
                ?? data.rootOverrides?[PenNodePatcher.childrenKey].flatMap(Self.nodes(in:))
                .map { Fill(children: $0, writer: placement.writer) }
            // A key starts at the last instance on it the component wrote.
            let holder = if let outer = placement.holder, entry.writer != PenOverrideKeyResolver.componentScope {
                Holder(
                    key: entry.key, outermostID: outer.outermostID, outermostScope: outer.outermostScope,
                    innerKey: entry.handOff?.key ?? node.id
                )
            } else {
                Holder(key: entry.key, outermostID: node.id, outermostScope: scope, innerKey: nil)
            }
            let entered = Placement(
                holder: holder, writer: fill?.writer ?? scope, placement: scope,
                fills: inner, visited: placement.visited.union([component.id])
            )
            return (fill?.children ?? component.kind.inlineChildren).map { Work(node: $0, placement: entered) }
        }

        /// The component a `ref` clones, following alias chains, or `nil` for a
        /// missing one or one whose loop is already on this chain
        /// (``ComponentLoopIndex/closesLoop(entering:onChain:)``).
        private func component(named ref: String, visited: Set<String>) -> PenNode? {
            var seen = visited
            var current = ref
            while !loops.closesLoop(entering: current, onChain: seen), let node = registry[current] {
                seen.insert(current)
                guard case let .ref(inner) = node.kind else { return node }
                current = inner.ref
            }
            return nil
        }

        /// The `children` a `descendants` entry writes, decoded, or `nil`.
        private static func children(of override: PenDescendantOverride) -> [PenNode]? {
            override.properties[PenNodePatcher.childrenKey].flatMap(nodes(in:))
        }

        /// A `children` value decoded, or `nil` when it is not a list of nodes.
        private static func nodes(in value: AnyCodable) -> [PenNode]? {
            PenNodePatcher.decoded([PenNode].self, from: value)
        }
    }
}
