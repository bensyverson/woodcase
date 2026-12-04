//
//  PenOverrideKeyResolver+Builder.swift
//  Woodcase
//

import Foundation

extension PenOverrideKeyResolver {
    /// Walks a component the way ``PenRefExpander`` expands it, recording each node's
    /// key and who wrote it, without building the expansion itself.
    ///
    /// Every `descendants` map the walk passes is carried down with the instance it is
    /// written on, and each of its entries is applied to the node it keys when the walk
    /// reaches it: a `children` fill or a replacement changes what lies below, and who
    /// wrote it.
    struct Builder: Friendly {
        /// The registry's component loops, which stop the walk where they stop the
        /// expansion.
        let loops: ComponentLoopIndex

        /// The nodes placed so far, by Pen's key.
        private(set) var entries: [String: Entry] = [:]

        /// Pen's key for each expansion path placed.
        private(set) var keys: [String: String] = [:]

        /// The keys of the instances that draw a variant, or hold one that does.
        private(set) var variantHolders: Set<String> = []

        /// Every instance the walk has entered, by index.
        private var holders: [Holder] = []

        /// The next unused scope number.
        private var nextScope = PenOverrideKeyResolver.componentScope + 1

        /// Creates a builder.
        ///
        /// - Parameter loops: The registry's component loops.
        init(loops: ComponentLoopIndex) {
            self.loops = loops
        }

        /// One node still to place.
        private struct Work: Friendly {
            /// The node, as its writer wrote it.
            var node: PenNode

            /// Where it is placed.
            var placement: Placement
        }

        /// An instance the walk has entered.
        private struct Holder: Friendly {
            /// Pen's key for it, or `nil` for one no key names.
            var key: String?

            /// Its own id, which keys spell.
            var id: String

            /// Its expansion path, which addresses spell.
            var path: String

            /// The scope that wrote it.
            var writer: Int

            /// The scope its component's tree is placed in.
            var scope: Int

            /// The instance holding it, or `nil` in the component's own tree.
            var parent: Int?
        }

        /// One entry of a `descendants` map the walk is carrying down.
        private struct Write: Friendly {
            /// The key, in the map's instance's terms.
            var key: String

            /// The entry.
            var override: PenDescendantOverride

            /// The scope whose JSON holds the entry.
            var writer: Int
        }

        /// One instance's `descendants` map.
        private struct Anchor: Friendly {
            /// The instance carrying it.
            var holder: Int

            /// Its entries, by the id each key ends in.
            var writes: [String: [Write]]
        }

        /// Children written into a node, and the scope that wrote them.
        private struct Fill: Friendly {
            /// The nodes, as written.
            var children: [PenNode]

            /// The scope whose JSON holds them.
            var writer: Int
        }

        /// Where a node is placed, and what reaches it from above.
        private struct Placement: Friendly {
            /// The instance holding the node, or `nil` in the component's own tree.
            var holder: Int?

            /// The scope that wrote the node.
            var writer: Int

            /// The scope whose expansion the node sits in.
            var placement: Int

            /// The maps reaching this placement, outermost instance first.
            var anchors: [Anchor]

            /// The component ids on this chain, so a cycle stops.
            var visited: Set<String>
        }

        /// A node once the maps reaching it have been applied.
        private struct Placed: Friendly {
            /// The node, or the one written in its place.
            var node: PenNode

            /// The scope that wrote it.
            var writer: Int

            /// The children written into it, if any.
            var fill: Fill?
        }

        /// Places a component's tree, as the component itself wrote it. The root is not
        /// placed: no key names it.
        ///
        /// The walk keeps its pending nodes in an array rather than on the call stack:
        /// it follows every nested instance to the bottom, so it is as deep as the whole
        /// expansion, and a debug build's frames would overflow a task's stack.
        ///
        /// - Parameters:
        ///   - component: The component root, with its children.
        ///   - lookup: The component an id names, with its children, or `nil`.
        mutating func placeRoot(_ component: PenNode, lookup: (String) -> PenNode?) {
            let scope = PenOverrideKeyResolver.componentScope
            let placement = Placement(writer: scope, placement: scope, anchors: [], visited: [component.id])
            var work = component.kind.inlineChildren.reversed().map { Work(node: $0, placement: placement) }
            while let next = work.popLast() {
                work += place(next, lookup: lookup).reversed()
            }
        }

        /// Records one node, and answers the nodes the expansion puts directly below it.
        private mutating func place(_ work: Work, lookup: (String) -> PenNode?) -> [Work] {
            let placement = work.placement
            let placed = applying(placement.anchors, to: work.node, under: placement)
            let parentPath = placement.holder.map { holders[$0].path + String(NodeAddress.separator) } ?? ""
            let path = parentPath + work.node.id
            let recorded = record(placed, at: path, in: placement)

            guard case let .ref(data) = placed.node.kind else {
                var inner = placement
                inner.writer = placed.fill?.writer ?? placed.writer
                return (placed.fill?.children ?? placed.node.kind.inlineChildren).map { Work(node: $0, placement: inner) }
            }
            guard let (component, chain) = component(placing: data, visited: placement.visited, lookup: lookup)
            else { return [] }
            let scope = nextScope
            nextScope += 1
            holders.append(Holder(
                key: recorded, id: placed.node.id, path: path, writer: placed.writer, scope: scope, parent: placement.holder
            ))
            let holder = holders.count - 1
            if loops.variants.sets.keys.contains(where: { chain.contains($0) && !placement.visited.contains($0) }) {
                markVariantHolders(from: holder)
            }

            var anchors = placement.anchors
            if let descendants = data.descendants, !descendants.isEmpty {
                var writes: [String: [Write]] = [:]
                for (key, override) in descendants.sorted(by: { $0.key < $1.key }) {
                    guard let last = key.split(separator: NodeAddress.separator).last else { continue }
                    writes[String(last), default: []].append(Write(key: key, override: override, writer: placed.writer))
                }
                anchors.append(Anchor(holder: holder, writes: writes))
            }

            // The root's children are replaced by what an outer entry writes onto the
            // ref node, else by the ref node's own `children`.
            let fill = placed.fill ?? data.rootOverrides?[PenNodePatcher.childrenKey]
                .flatMap(Self.nodes(in:))
                .map { Fill(children: $0, writer: placed.writer) }
            let entered = Placement(
                holder: holder, writer: fill?.writer ?? scope, placement: scope,
                anchors: anchors, visited: chain
            )
            return (fill?.children ?? component.kind.inlineChildren).map { Work(node: $0, placement: entered) }
        }

        /// A node with every entry keying it applied, the innermost instance's first, so
        /// an outer one wins, as the expansion hands it down.
        private func applying(_ anchors: [Anchor], to node: PenNode, under placement: Placement) -> Placed {
            var placed = Placed(node: node, writer: placement.writer, fill: nil)
            for anchor in anchors.reversed() {
                // Looked up by the id the node has now: an inner replacement renames it.
                guard let candidates = anchor.writes[placed.node.id],
                      let key = key(
                          of: placed.node.id, writtenBy: placed.writer,
                          under: placement.holder, from: anchor.holder
                      )?.key,
                      let write = candidates.first(where: { $0.key == key })
                else { continue }
                if write.override.isObjectReplacement {
                    guard let replacement = PenNodePatcher.decoded(
                        PenNode.self, from: .dictionary(write.override.properties)
                    ) else { continue }
                    placed = Placed(node: replacement, writer: write.writer, fill: nil)
                } else if let children = write.override.properties[PenNodePatcher.childrenKey]
                    .flatMap(Self.nodes(in:))
                {
                    placed.fill = Fill(children: children, writer: write.writer)
                }
            }
            return placed
        }

        /// Marks an instance, and every instance around it, as holding a variant.
        private mutating func markVariantHolders(from holder: Int) {
            var current: Int? = holder
            while let index = current {
                if let key = holders[index].key {
                    variantHolders.insert(key)
                }
                current = holders[index].parent
            }
        }

        /// Records a placed node under its key and its path, the first of each winning.
        private mutating func record(_ placed: Placed, at path: String, in placement: Placement) -> String? {
            let id = placed.node.id
            guard let found = key(of: id, writtenBy: placed.writer, under: placement.holder, from: nil)
            else { return nil }
            var handOff: HandOff?
            if let top = found.top,
               let inner = key(of: id, writtenBy: placed.writer, under: placement.holder, from: top)
            {
                handOff = HandOff(instanceID: holders[top].id, key: inner.key)
            }
            if keys[path] == nil {
                keys[path] = found.key
            }
            if entries[found.key] == nil {
                entries[found.key] = Entry(
                    key: found.key, path: path, handOff: handOff,
                    writer: placed.writer, placement: placement.placement, name: placed.node.common.name
                )
            }
            return found.key
        }

        /// The key Pen keeps for a node in the map of one instance — or of the component
        /// itself, for `anchor` `nil` — and the instance the key starts at.
        ///
        /// A node that map's component wrote is its bare id. Any other is spelled from
        /// the innermost instance around it that the component wrote.
        ///
        /// - Returns: `nil` for a node the map cannot key: content written into the
        ///   instance from outside its component.
        private func key(
            of id: String, writtenBy writer: Int, under holder: Int?, from anchor: Int?
        ) -> (key: String, top: Int?)? {
            let scope = anchor.map { holders[$0].scope } ?? PenOverrideKeyResolver.componentScope
            if writer == scope {
                return (id, nil)
            }
            var steps = [id]
            var current = holder
            while let index = current, index != anchor {
                steps.append(holders[index].id)
                if holders[index].writer == scope {
                    return (steps.reversed().joined(separator: String(NodeAddress.separator)), index)
                }
                current = holders[index].parent
            }
            return nil
        }

        /// The component a `ref` clones, as the expansion clones it — the end of its
        /// alias chain with each link's overrides applied, so the nodes a link writes
        /// are placed — and the chain below it. `nil` for a missing one or one whose
        /// loop is already on this chain (``ComponentLoopIndex/closesLoop(entering:onChain:)``).
        private func component(
            placing data: PenNode.RefData, visited: Set<String>, lookup: (String) -> PenNode?
        ) -> (PenNode, Set<String>)? {
            guard !loops.closesLoop(entering: data.ref, onChain: visited),
                  let found = PenRefExpander.resolveChain(
                      of: data.ref, variant: data.variant, visited: visited, loops: loops, lookup: lookup
                  )
            else { return nil }
            if case .ref = found.0.kind {
                return nil
            }
            return found
        }

        /// A `children` value decoded, or `nil` when it is not a list of nodes.
        private static func nodes(in value: AnyCodable) -> [PenNode]? {
            PenNodePatcher.decoded([PenNode].self, from: value)
        }
    }
}
