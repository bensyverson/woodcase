//
//  EditableDocument+FillInstances.swift
//  Woodcase
//

import Foundation

/// The instances a stored ref's overrides write, which no stored node holds: in slot
/// fills, as `descendants` entries that replace a node with a `type: ref`, and as ones
/// that repoint a nested `ref` by writing `ref` over it.
///
/// Each is inline JSON in that ref's `descendants` map, so ``instanceIDs(ofComponent:)``,
/// which reads the flat store, cannot see it. It still expands like any other instance,
/// and breaks as loudly when its component goes, so every guard that counts the instances
/// a change would strand counts these too, and a delete under
/// ``EditOperation/DeleteNode/Instances/detach`` detaches them where they stand
/// (``FillInstanceDetacher``).
extension EditableDocument {
    /// Every instance of a component written inside a slot fill, or as a `descendants`
    /// entry replacing a node or repointing a nested `ref`.
    ///
    /// Such an instance has no stored identity, so it is named by its expanded address:
    /// the stored ref that writes it, each instance stepped into, then its own id
    /// (`Card1/Btn2`, `Card1/Tag/Btn3`) — or, for a replacement or a repoint, its key
    /// (`Row1/Pin`, `Outer1/row/Pin`) — the instance path `tree --expand` prints and
    /// ``resolve(_:tags:)-(String,_)`` reads. An instance inside the fill of another
    /// instance of the same component is left out: it goes with that one.
    ///
    /// ``instanceIDs(ofComponent:)`` answers the stored instances; the two together are
    /// every instance the document draws of the component.
    ///
    /// - Parameter componentID: The component's node id.
    /// - Returns: The addresses, their stored refs ordered by full name path as
    ///   ``instanceIDs(ofComponent:)`` orders them, each one's in key and tree order.
    public func instanceIDsInFills(ofComponent componentID: String) -> [String] {
        instancesInFills(ofComponent: componentID).map(\.address)
    }

    /// Every instance of a component written inside a slot fill, or as a `descendants`
    /// entry replacing a node, with the ref that writes it and how.
    ///
    /// - Parameter componentID: The component's node id.
    /// - Returns: The instances, as ``instanceIDsInFills(ofComponent:)`` orders them.
    public func instancesInFills(ofComponent componentID: String) -> [FillInstance] {
        fillInstances(of: [componentID], in: fillHosts(outside: []))
    }

    /// The addresses of the instances of some components that stored refs' overrides
    /// write, the overrides of some stored refs left out.
    ///
    /// - Parameters:
    ///   - components: The components.
    ///   - skipped: Stored refs whose overrides are not read — ones a change removes.
    /// - Returns: The addresses, as ``instanceIDsInFills(ofComponent:)`` orders them.
    func instanceIDsInFills(of components: Set<String>, outside skipped: Set<String>) -> [String] {
        fillInstances(of: components, in: fillHosts(outside: skipped)).map(\.address)
    }

    /// ``instanceIDsInFills(of:outside:)``, leaving out those under an entry the
    /// expansion does not apply, at any depth: the instances a detaching delete rewrites.
    func appliedInstanceIDsInFills(of components: Set<String>, outside skipped: Set<String>) -> [String] {
        fillInstances(of: components, in: appliedFillHosts(outside: skipped)) { ref, key, map in
            appliesFillKey(key, among: map, onInstanceOf: ref)
        }.map(\.address)
    }

    /// Whether the expansion applies a key of the `descendants` map of an instance
    /// written inside a fill. A component this document cannot read has no key that can
    /// be judged, and answers `true`.
    func appliesFillKey(_ key: String, among map: [String: [String: AnyCodable]], onInstanceOf ref: String) -> Bool {
        guard let componentID = componentRootID(of: PenNode.RefData(ref: ref)),
              let resolver = aliasKeyResolver(ofRef: ref) ?? overrideKeyResolver(ofComponent: componentID)
        else { return true }
        return resolver.applies(key, among: map)
    }

    /// ``instanceIDsInFills(of:outside:)``, each with its ref and placement.
    private func fillInstances(
        of components: Set<String>, in hosts: [SlotFillHost],
        applies: FillInstanceDetacher.KeyFilter = { _, _, _ in true }
    ) -> [FillInstance] {
        let cache = PenRefExpander.ResolverCache(loops: componentLoopIndex)
        // Materialized only for a document that repoints at one of the components.
        var materialized: [String: PenNode]?
        let registry = { [self] () -> [String: PenNode] in
            let built = materialized ?? materializedComponents()
            materialized = built
            return built
        }
        return withoutActuallyEscaping(registry) { registry in
            let repoints = FillInstanceDetacher.repoints(of: components, registry: registry, cache: cache)
            return hosts.flatMap { host in
                written(by: host, naming: components, reading: repoints).flatMap { fill in
                    FillInstanceDetacher.instances(
                        of: components, inEntry: fill.entry, key: fill.key, base: host.base, applies: applies,
                        position: fill.repoint?.position, repoints: repoints
                    )
                    .map { site in
                        let placement: FillInstance.Placement = if site.repoints {
                            .repoint
                        } else if site.replaces {
                            .replacement
                        } else {
                            .fill
                        }
                        return FillInstance(address: site.address, refID: host.refID, placement: placement)
                    }
                }
            }
        }
    }

    /// One entry of a stored ref's map as the walks read it.
    private struct WrittenEntry {
        /// Its key.
        var key: String

        /// Its raw properties, a repoint's those of the replacement that draws the same.
        var entry: [String: AnyCodable]

        /// The repoint it is, when it is one.
        var repoint: RepointReplacement?
    }

    /// The entries of a host that can write an instance of some components: a repoint at
    /// one read as its replacement, other repoints and the entries a replacement takes
    /// into itself left out.
    private func written(
        by host: SlotFillHost, naming components: Set<String>, reading repoints: FillInstanceDetacher.Repoints
    ) -> [WrittenEntry] {
        var json: [String: AnyCodable]?
        var consumed: Set<String> = []
        return host.fills.compactMap { fill in
            guard !consumed.contains(fill.key) else { return nil }
            guard let target = RepointReplacement.target(of: fill.entry) else {
                return WrittenEntry(key: fill.key, entry: fill.entry)
            }
            guard components.contains(target), let node = nodes[host.refID] else { return nil }
            if json == nil, case let .dictionary(object)? = try? SlotJSON.json(of: node) {
                json = object
            }
            guard let object = json, let repoint = repoints(object, fill.key) else { return nil }
            consumed.formUnion(repoint.consumed)
            return WrittenEntry(key: fill.key, entry: repoint.entry, repoint: repoint)
        }
    }

    /// One override that detaches, in place, the instances of the components a delete
    /// removes that a stored ref's `descendants` entry writes, and what the connector
    /// ends naming them name afterward.
    struct PlannedFillDetach: Friendly {
        /// The override: the entry's keys the detach changes, and the ones it removes.
        var override: EditOperation.OverrideDescendant

        /// What a connector end naming one of the instances, or a node drawn inside one,
        /// names once the override has run: expanded address → the copy's
        /// (``FillInstanceDetacher/endMapping``).
        var endMapping: [String: String]

        /// How the keys that reach the instances from outside move, for a fill written
        /// inside a component.
        var rekeys: [DetachRekey] = []

        /// How the keys naming the nodes the detached repoints were written over move.
        var moves: [RepointMove] = []
    }

    /// The overrides that detach, in place, every instance of the components a delete
    /// removes that a surviving ref's overrides write: one per stored ref and
    /// `descendants` key.
    ///
    /// An entry under a spelling Pen drops draws nothing, so it is left as written
    /// (``appliesOverrideKey(_:ofInstance:)``).
    ///
    /// A fill on a ref the delete removes goes with it, and one on an instance the delete
    /// detaches as a stored node is detached by that expansion
    /// (``detachPlans(deleting:)``), so neither is rewritten here. Each override is an
    /// ordinary edit — recorded, replicated and undone like any other — and they run
    /// before the stored detaches, touching none of the nodes those plans read; the
    /// connector ends into the instances they detach are rewritten after them
    /// (``connectorRewrites(for:)-(_:[PlannedFillDetach])``).
    ///
    /// - Parameters:
    ///   - op: The delete.
    ///   - plans: The stored detaches it makes, whose ids the fills' detaches avoid.
    /// - Returns: The overrides, empty for a delete that strands no fill instance or
    ///   is not under ``EditOperation/DeleteNode/Instances/detach``.
    func fillDetaches(
        deleting op: EditOperation.DeleteNode,
        besides plans: [PlannedDetach]
    ) -> [PlannedFillDetach] {
        guard op.instances == .detach, nodes[op.nodeID] != nil else { return [] }
        return fillDetaches(removing: descendantIDs(of: op.nodeID), besides: plans)
    }

    /// The slot-fill detaches removing a set of nodes needs: a node delete's or a page
    /// delete's.
    ///
    /// - Parameters:
    ///   - ids: Every node going away.
    ///   - plans: The stored detaches of the same run.
    /// - Returns: The overrides to write.
    func fillDetaches(removing ids: [String], besides plans: [PlannedDetach]) -> [PlannedFillDetach] {
        let doomed = Set(ids)
        let removed = doomed.filter { componentRegistry[$0] != nil }
        var taken = idsInUse
        for plan in plans {
            taken.formUnion(collectInsertedIDs(in: plan.subtree))
        }
        return fillDetaches(of: removed, outside: doomed.union(plans.map(\.refID)), avoiding: taken)
    }

    /// The overrides that detach, in place, every instance of some components a stored
    /// ref's overrides write, the overrides of some stored refs left out.
    ///
    /// - Parameters:
    ///   - components: The components whose instances to detach.
    ///   - skipped: Stored refs whose overrides are not rewritten.
    ///   - taken: The ids the detaches may not take.
    /// - Returns: One override per stored ref and key whose entry changes.
    func fillDetaches(
        of components: Set<String>,
        outside skipped: Set<String>,
        avoiding taken: Set<String>
    ) -> [PlannedFillDetach] {
        guard !components.isEmpty else { return [] }
        let hosts = appliedFillHosts(outside: skipped)
        // Most documents write no instance of the component into any override: answer
        // them without materializing the registry an expansion needs.
        guard !fillInstances(of: components, in: hosts).isEmpty else { return [] }

        let registry = materializedComponents()
        var detacher = FillInstanceDetacher(
            components: components,
            registry: registry,
            cache: PenRefExpander.ResolverCache(loops: componentLoopIndex),
            replica: crdtDocument?.peerID,
            taken: taken
        )
        let repoints = FillInstanceDetacher.repoints(of: components, registry: { registry }, cache: detacher.cache)
        var result: [PlannedFillDetach] = []
        for host in hosts {
            for fill in written(by: host, naming: components, reading: repoints) {
                var found: [String] = []
                detacher.endMapping = [:]
                detacher.rekeys = []
                detacher.repointed = []
                // The ids inside the entry follow the node's expansion path, which Pen's
                // key may start part way along.
                let path = descendantPath(forPenKey: fill.key, ofInstance: host.refID) ?? fill.key
                let rewritten = detacher.detaching(
                    entry: fill.entry, key: path, base: host.base, position: fill.repoint?.position, found: &found
                ) ?? [:]
                guard !found.isEmpty else { continue }
                let stored = host.fills.first { $0.key == fill.key }?.entry ?? [:]
                // First, while the entries still name nodes under the repoint.
                result += removals(of: fill.repoint?.consumed ?? [], from: host.refID)
                result.append(PlannedFillDetach(
                    override: EditOperation.OverrideDescendant(
                        refNodeID: host.refID,
                        descendantID: fill.key,
                        properties: rewritten.filter { stored[$0.key] != $0.value },
                        unset: stored.keys.filter { rewritten[$0] == nil }.sorted()
                    ),
                    endMapping: detacher.endMapping,
                    rekeys: componentRegistry[host.refID] != nil || isInsideComponent(host.refID)
                        ? detacher.rekeys.map { scoping($0, to: host.refID) } : [],
                    moves: detacher.repointed.flatMap {
                        repointMoves(of: $0, storedIn: host.refID, detachedInto: components)
                    }
                ))
            }
        }
        return keyedAfterMoves(result)
    }

    /// Fill detaches with each override keyed as its ref's map is once the keys have
    /// moved, which happens first: an entry over a repoint another of them detaches
    /// moves to that copy. Those moved run last, a repoint under another before it.
    private func keyedAfterMoves(_ fills: [PlannedFillDetach]) -> [PlannedFillDetach] {
        let moves = fills.flatMap(\.moves)
        guard !moves.isEmpty else { return fills }
        let keyed = fills.map { fill -> (depth: Int, fill: PlannedFillDetach) in
            guard case let .ref(data)? = nodes[fill.override.refNodeID]?.kind else { return (0, fill) }
            let key = fill.override.descendantID
            var result = fill
            result.override.descendantID = RepointMove.moving(key, ofInstanceOf: data.ref, by: moves) { $0 } ?? key
            return (RepointMove.depth(of: key, ofInstanceOf: data.ref, in: moves), result)
        }
        return keyed.enumerated()
            .sorted { ($0.element.depth, $0.offset) < ($1.element.depth, $1.offset) }
            .map(\.element.fill)
    }

    /// The overrides that remove the entries a repoint's replacement took into itself.
    private func removals(of keys: [String], from refID: String) -> [PlannedFillDetach] {
        guard case let .ref(data)? = nodes[refID]?.kind else { return [] }
        return keys.compactMap { key in
            guard let entry = data.descendants?[key] else { return nil }
            return PlannedFillDetach(
                override: EditOperation.OverrideDescendant(
                    refNodeID: refID, descendantID: key, properties: [:], unset: entry.properties.keys.sorted()
                ),
                endMapping: [:]
            )
        }
    }

    /// ``fillHosts(outside:)``, with only the entries the expansion applies: one under a
    /// spelling Pen drops draws nothing, and no edit rewrites it.
    private func appliedFillHosts(outside skipped: Set<String>) -> [SlotFillHost] {
        fillHosts(outside: skipped).compactMap { host in
            var applied = host
            applied.fills = host.fills.filter { appliesOverrideKey($0.key, ofInstance: host.refID) }
            return applied.fills.isEmpty ? nil : applied
        }
    }

    /// A stored ref whose overrides write nodes — slot fills, or replacements — and the
    /// entries that do.
    struct SlotFillHost: Friendly {
        /// One entry that writes nodes: a fill's `children`, a node replaced outright,
        /// or a nested `ref` repointed.
        struct Fill: Friendly {
            /// The key in the ref's `descendants` map.
            var key: String

            /// The entry's raw properties.
            var entry: [String: AnyCodable]
        }

        /// The stored `ref` node.
        var refID: String

        /// Its entries that write nodes, keys sorted.
        var fills: [Fill]

        /// The expanded-id prefix the ref's own nodes answer to (`Card1/`).
        var base: String {
            refID + String(NodeAddress.separator)
        }
    }

    /// Every stored ref whose overrides write nodes, ordered by full name path, skipping
    /// some.
    ///
    /// - Parameter skipped: Stored refs to leave out.
    /// - Returns: The refs and their entries.
    func fillHosts(outside skipped: Set<String>) -> [SlotFillHost] {
        nodes
            .compactMap { id, node -> SlotFillHost? in
                guard !skipped.contains(id), case let .ref(data) = node.kind, let descendants = data.descendants
                else { return nil }
                let fills = descendants.keys.sorted().compactMap { key -> SlotFillHost.Fill? in
                    guard let entry = descendants[key]?.properties,
                          SlotJSON.children(of: entry) != nil || SlotJSON.isRef(entry)
                          || RepointReplacement.target(of: entry) != nil
                    else { return nil }
                    return SlotFillHost.Fill(key: key, entry: entry)
                }
                return fills.isEmpty ? nil : SlotFillHost(refID: id, fills: fills)
            }
            .sorted { (namePath(of: $0.refID), $0.refID) < (namePath(of: $1.refID), $1.refID) }
    }
}
