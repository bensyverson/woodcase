//
//  EditableDocument+FillInstances.swift
//  Woodcase
//

import Foundation

/// The instances a stored ref's overrides write, which no stored node holds: in slot
/// fills, and as `descendants` entries that replace a node with a `type: ref`.
///
/// Either is inline JSON in that ref's `descendants` map, so ``instanceIDs(ofComponent:)``,
/// which reads the flat store, cannot see it. It still expands like any other instance,
/// and breaks as loudly when its component goes, so every guard that counts the instances
/// a change would strand counts these too, and a delete under
/// ``EditOperation/DeleteNode/Instances/detach`` detaches them where they stand
/// (``FillInstanceDetacher``).
extension EditableDocument {
    /// Every instance of a component written inside a slot fill, or as a `descendants`
    /// entry replacing a node.
    ///
    /// Such an instance has no stored identity, so it is named by its expanded address:
    /// the stored ref that writes it, each instance stepped into, then its own id
    /// (`Card1/Btn2`, `Card1/Tag/Btn3`) — or, for a replacement, the key it replaces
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
        hosts.flatMap { host in
            host.fills.flatMap { fill in
                FillInstanceDetacher.instances(
                    of: components, inEntry: fill.entry, key: fill.key, base: host.base, applies: applies
                )
                .map { site in
                    FillInstance(
                        address: site.address, refID: host.refID,
                        placement: site.replaces ? .replacement : .fill
                    )
                }
            }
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
        guard hosts.contains(where: { host in
            host.fills.contains {
                !FillInstanceDetacher.instances(of: components, inEntry: $0.entry, key: $0.key, base: host.base).isEmpty
            }
        }) else { return [] }

        var detacher = FillInstanceDetacher(
            components: components,
            registry: materializedComponents(),
            cache: PenRefExpander.ResolverCache(loops: componentLoopIndex),
            replica: crdtDocument?.peerID,
            taken: taken
        )
        var result: [PlannedFillDetach] = []
        for host in hosts {
            for fill in host.fills {
                var found: [String] = []
                detacher.endMapping = [:]
                detacher.rekeys = []
                // The ids inside the entry follow the node's expansion path, which Pen's
                // key may start part way along.
                let path = descendantPath(forPenKey: fill.key, ofInstance: host.refID) ?? fill.key
                let rewritten = detacher.detaching(entry: fill.entry, key: path, base: host.base, found: &found) ?? [:]
                guard !found.isEmpty else { continue }
                result.append(PlannedFillDetach(
                    override: EditOperation.OverrideDescendant(
                        refNodeID: host.refID,
                        descendantID: fill.key,
                        properties: rewritten.filter { fill.entry[$0.key] != $0.value },
                        unset: fill.entry.keys.filter { rewritten[$0] == nil }.sorted()
                    ),
                    endMapping: detacher.endMapping,
                    rekeys: componentRegistry[host.refID] != nil || isInsideComponent(host.refID) ? detacher.rekeys : []
                ))
            }
        }
        return result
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
        /// One entry that writes nodes: a fill's `children`, or a node replaced outright.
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
                    else { return nil }
                    return SlotFillHost.Fill(key: key, entry: entry)
                }
                return fills.isEmpty ? nil : SlotFillHost(refID: id, fills: fills)
            }
            .sorted { (namePath(of: $0.refID), $0.refID) < (namePath(of: $1.refID), $1.refID) }
    }
}
