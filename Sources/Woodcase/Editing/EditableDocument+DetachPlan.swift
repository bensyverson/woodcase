//
//  EditableDocument+DetachPlan.swift
//  Woodcase
//

import Foundation

/// What a run of detaches will write, worked out before any of them runs.
///
/// A detach's ids are derived (``SubtreeIDPlan/detaching(_:refID:replica:avoiding:)``), so the
/// subtree it will insert is known in advance. Every path that detaches — a plain
/// detach, a detaching delete, their collaborative forms — and every inverse prepared
/// for one asks this one function, so what the inverse names is what the detach does.
extension EditableDocument {
    /// One planned detach: the ref, where it sits, and the subtree that will replace it.
    struct PlannedDetach {
        /// What the detach leaves where the ref was.
        enum Form: Friendly {
            /// A copy under new ids, the ref gone.
            case copy
            /// The component the ref was: a reusable ref keeps its id and stays
            /// reusable, and the keys that reached the copied nodes through it move
            /// to the copy (``ComponentRekey``).
            case component(ComponentRekey)
        }

        /// What the detach leaves in the ref's place.
        var form: Form

        /// The ref being detached.
        var refID: String
        /// The ref's parent, or `nil` at the root.
        var parentID: String?
        /// The ref's index among its siblings.
        var index: Int?
        /// The page a top-level ref is on; `nil` for a ref with a parent.
        var pageID: String?
        /// The expansion with its derived ids, ready to insert in the ref's place.
        var subtree: PenNode
        /// Expanded id → derived id, for every node of the subtree.
        var idMapping: [String: String]
        /// What a connector end names → derived id: ``idMapping``, and each instance's
        /// path (`ref`, `ref/row`) → the derived id of the root it expands to, the
        /// spelling a connector end uses for an instance (``connectorRewrites(for:)``).
        var endMapping: [String: String]
        /// How the keys that reach the ref from outside move, for one inside a component.
        var outsideRekey: DetachRekey?
        /// How the keys naming the nodes move that repoints written out inside the copy
        /// were written over (``copyMoves(of:replacementID:in:detachedInto:)``).
        var moves: [RepointMove] = []
    }

    /// The ids no detach may mint: every id the document holds, and in a collaborative
    /// session every id the replica has deleted, which a peer still holds as a tombstone.
    var detachTakenIDs: Set<String> {
        var taken = Set(nodes.keys).union(pageIDs)
        if let tombstones = crdtDocument?.tombstones {
            taken.formUnion(tombstones)
        }
        return taken
    }

    /// Plans a run of detaches, in order.
    ///
    /// In collaborative mode the ids are namespaced by this replica's peer id, so two peers
    /// detaching one instance concurrently create distinct nodes. Each plan avoids the ids
    /// the ones before it take. The avoided set only grows —
    /// a ref's own id stays avoided after its detach removes it — so the plans do not
    /// depend on how the earlier detaches are carried out, only on the document they
    /// start from.
    ///
    /// - Parameters:
    ///   - refIDs: The refs to detach, in the order they will be detached.
    ///   - dropping: Components whose instances are left out of every expansion — the
    ///     ones a delete is removing (see ``detachPlans(deleting:)``).
    ///   - doomed: Every node going away, whose fills no longer hold the ids they write.
    ///   - theme: Theme axes pinned over the default, under which a variants set is laid
    ///     out to place an instance that writes no position.
    ///   - cache: The cache every expansion of the run shares, so a variants set many of
    ///     the refs place is laid out once; `nil` makes one for the document.
    /// - Returns: One plan per ref.
    /// - Throws: ``EditingError/nodeNotFound(id:)`` or ``EditingError/notARefNode(id:)``.
    func detachPlans(
        for refIDs: [String], dropping: Set<String> = [], releasing doomed: Set<String> = [],
        theme: [String: String] = [:], cache: PenRefExpander.ResolverCache? = nil
    ) throws -> [PlannedDetach] {
        var taken = detachTakenIDs
        // The ids the fills that stay write, which a copy's must not repeat.
        let gone = doomed.union(refIDs)
        var written = Set(nodes.values.filter { !gone.contains($0.id) }.flatMap(SubtreeIDPlan.writtenIDs(by:)))
        var plans: [PlannedDetach] = []
        let cache = cache ?? resolverCache(theme: theme)
        var fills = dropping.isEmpty ? nil : FillInstanceDetacher(
            components: dropping,
            registry: materializedComponents(),
            cache: cache,
            replica: crdtDocument?.peerID,
            taken: idsInUse,
            held: written
        )
        for refID in refIDs {
            try requireRef(refID)
            let expansion = try detachExpansion(of: refID, expanding: dropping, cache: cache)
            var expanded = Self.removingInstances(of: dropping, from: expansion)
            var innerRekeys: [DetachRekey] = []
            var innerRepoints: [FillInstanceDetacher.Repointed] = []
            if var detacher = fills {
                // An instance of a dropped component in a fill one of the expansion's own
                // instances writes would be stranded too: it is detached in that fill.
                detacher.taken.formUnion(taken)
                detacher.rekeys = []
                detacher.repointed = []
                detacher.held = written
                expanded = detacher.detachingFills(within: expanded)
                written = detacher.held
                innerRekeys = detacher.rekeys
                innerRepoints = detacher.repointed
                taken.formUnion(detacher.taken)
                fills = detacher
            }
            var ids = SubtreeIDPlan.detaching(
                expanded, refID: refID, replica: crdtDocument?.peerID, avoiding: taken
            )
            let keepsComponent = try keepsComponent(refID, expandingTo: expanded)
            if keepsComponent {
                ids.keepRootID(refID, of: expanded)
            }
            taken.formUnion(ids.ids)
            // The nodes in the copy's fills take derived ids too, or the copy repeats the
            // ones the component's own fills hold.
            let fillIDs = SubtreeIDPlan.detachingFills(
                in: expanded, refID: refID, replica: crdtDocument?.peerID, avoiding: taken, holding: &written
            )
            taken.formUnion(fillIDs.ids.values)

            let parentID = parents[refID]
            let index: Int? = if let parentID {
                children[parentID]?.firstIndex(of: refID)
            } else {
                rootPosition(of: refID)?.index
            }
            let idMapping = ids.replacements.merging(fillIDs.addresses) { first, _ in first }
            let endMapping = Self.endMapping(of: expanded, refID: refID, idMapping: idMapping)
            var subtree = SlotJSON.applyingFillRenames(fillIDs.ids, to: ids.applied(to: expanded))
            var form = PlannedDetach.Form.copy
            if keepsComponent {
                subtree = try keepingComponent(subtree, of: refID)
                form = .component(ComponentRekey(componentID: refID, endMapping: endMapping))
            }
            var outsideRekey = detachRekey(of: refID, endMapping: endMapping)
            outsideRekey?.inner = innerRekeys
            outsideRekey?.expandedInTurn = dropping
            var plan = PlannedDetach(
                form: form,
                refID: refID,
                parentID: parentID,
                index: index,
                pageID: rootPages[refID],
                subtree: subtree,
                idMapping: idMapping,
                endMapping: endMapping,
                outsideRekey: outsideRekey
            )
            plan.moves = innerRepoints.flatMap { repoint in
                copyMoves(of: repoint.position, replacementID: repoint.replacementID, in: plan, detachedInto: dropping)
            }
            plans.append(plan)
        }
        return rekeyingSubtrees(of: plans)
    }

    /// Plans the detaches a delete under ``EditOperation/DeleteNode/Instances/detach``
    /// makes: one per instance it would strand.
    ///
    /// Each detach expands its instance one level, as a plain detach does, except that
    /// an instance nested in it of a component the delete removes would be stranded
    /// too, so it expands in turn. An instance of a component that renders itself still
    /// expands with the inner instance that closes the cycle left as a `ref` — the
    /// expansion stops where it would repeat — and once the delete removes that
    /// component such a ref would name nothing, so it is left out: what it drew is going
    /// away with the delete. An instance of one written into a slot fill that a nested
    /// instance carries is detached in that fill (``FillInstanceDetacher``). No ref
    /// survives that names a deleted component, and the delete's inverse, which reads
    /// these same plans, puts the instance back as it was.
    ///
    /// - Parameters:
    ///   - op: The delete.
    ///   - theme: Theme axes pinned over the default; see ``detachPlans(for:dropping:releasing:theme:cache:)``.
    ///     Applying the delete passes none (it carries no theme), so a themed caller
    ///     detaches the instances itself first (``EditPlanner``'s themed delete plans).
    /// - Returns: One plan per stranded instance; empty for a delete that strands none.
    /// - Throws: ``EditingError/componentHasInstances(componentID:instanceIDs:)`` for a
    ///   delete that strands instances it may not detach, as ``instancesToDetach(for:)``.
    func detachPlans(deleting op: EditOperation.DeleteNode, theme: [String: String] = [:]) throws -> [PlannedDetach] {
        let stranded = try instancesToDetach(for: op)
        guard !stranded.isEmpty else { return [] }
        return try detachPlans(stranding: stranded, removing: descendantIDs(of: op.nodeID), theme: theme)
    }

    /// The detaches of the instances a removal strands.
    ///
    /// - Parameters:
    ///   - stranded: The instances, from ``instancesToDetach(removing:target:_:)``.
    ///   - doomed: Every node going away.
    ///   - theme: Theme axes pinned over the default; see ``detachPlans(for:dropping:releasing:theme:cache:)``.
    /// - Returns: One plan per instance.
    /// - Throws: ``EditingError`` if an instance cannot be detached.
    func detachPlans(
        stranding stranded: [String], removing doomed: [String], theme: [String: String] = [:]
    ) throws -> [PlannedDetach] {
        guard !stranded.isEmpty else { return [] }
        let removed = Set(doomed.filter { componentRegistry[$0] != nil })
        let plans = try detachPlans(for: detachOrder(of: stranded), dropping: removed, releasing: Set(doomed), theme: theme)
        // A copy is written after the fills, and may hold keys that reach into a fill
        // the same delete detaches in place.
        return rekeyingSubtrees(of: plans, by: fillDetaches(removing: doomed, besides: plans))
    }

    /// Some instances in the order a run detaches them: those that keep their component
    /// last, each otherwise in the order given.
    ///
    /// A detach that writes a repoint out as a replacement carries the keys of the
    /// `ref` it repoints away from, spelled as the component the repoint names reads
    /// them. A reusable `ref` that is that component, detached first, takes new ids for
    /// what it cloned and moves only the keys written by then, so the replacement is
    /// written before it and moved with the rest.
    ///
    /// - Parameter refIDs: The refs to detach.
    /// - Returns: The same refs, those that stay components after the others.
    func detachOrder(of refIDs: [String]) -> [String] {
        let keeping = { (id: String) in self.componentRegistry[id] != nil && self.nodes[id]?.isComponentDefinition == true }
        return refIDs.filter { !keeping($0) } + refIDs.filter(keeping)
    }

    /// What a detach writes in an instance's place: the instance expanded one level.
    ///
    /// Its overrides are baked into the nodes its component wrote, and the instances
    /// nested in it stay instances, linked to their components, each carrying the
    /// overrides the detached instance made inside it as its own `descendants`
    /// (``PenRefExpander/expandInstanceLevel(refNode:registry:cache:expandingNestedInstancesOf:)``;
    /// Ben, 2026-10-27, Penumbra spec §13). A nested instance of a component in
    /// `components` would name nothing once the delete removing it lands, so it expands
    /// in turn.
    ///
    /// - Parameters:
    ///   - refID: The ref being detached.
    ///   - components: Components whose nested instances expand too.
    ///   - cache: The run's cache.
    /// - Returns: The expansion, its ids the ref's prefixed spelling.
    /// - Throws: ``EditingError/nodeNotFound(id:)``.
    private func detachExpansion(
        of refID: String, expanding components: Set<String>, cache: PenRefExpander.ResolverCache
    ) throws -> PenNode {
        try PenRefExpander.expandInstanceLevel(
            refNode: requireNode(refID),
            registry: materializedComponents(),
            cache: cache,
            expandingNestedInstancesOf: components
        )
    }

    /// An expansion without the instances of some components.
    ///
    /// - Parameters:
    ///   - components: The components whose instances to leave out.
    ///   - expanded: The expansion.
    /// - Returns: The expansion, every `ref` naming one of `components` removed below its
    ///   root.
    static func removingInstances(of components: Set<String>, from expanded: PenNode) -> PenNode {
        guard !components.isEmpty else { return expanded }
        return PenTreeRewrite.rewrite(expanded, context: true) { node, isRoot in
            if !isRoot, case let .ref(data) = node.kind, components.contains(data.ref) {
                return .drop
            }
            return .descend(node, false)
        } ?? expanded
    }
}
