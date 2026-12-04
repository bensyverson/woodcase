//
//  EditableDocument+Detach.swift
//  Woodcase
//

import Foundation

/// Result of a detach operation, providing the ID mapping and new root.
public struct DetachResult: Friendly {
    /// Mapping from old (prefixed) IDs to new compact IDs.
    public var idMapping: [String: String]
    /// The ID of the new root node that replaced the ref.
    public var rootNodeID: String
}

public extension EditableDocument {
    /// Deletes a node and its descendants, detaching any instances it would strand —
    /// those a slot fill writes included, detached in place in their fill.
    ///
    /// This is what ``apply(_:)`` runs for ``EditOperation/deleteNode(_:)``. Use this
    /// overload when you need the ``DetachResult`` of each instance that was detached
    /// — the expanded roots it names are the ones ``prepareInverse(of:)`` already
    /// named before the delete ran.
    ///
    /// - Parameter op: The delete operation parameters.
    /// - Returns: One result per instance detached, empty for an ordinary delete.
    /// - Throws: ``EditingError/nodeNotFound(id:)`` if the node doesn't exist, or
    ///   ``EditingError/componentHasInstances(componentID:instanceIDs:)`` if the delete
    ///   would strand instances and ``EditOperation/DeleteNode/instances`` is
    ///   ``EditOperation/DeleteNode/Instances/refuse``.
    @discardableResult
    func deleteNode(_ op: EditOperation.DeleteNode) throws -> [DetachResult] {
        try requireNode(op.nodeID)
        let allIDs = descendantIDs(of: op.nodeID)

        // The whole subtree is the subject: it may hold a component definition, or
        // sit inside one. This is a mutating entry point of its own — ``apply(_:)``
        // delegates to it — so it carries the rule itself.
        return try invalidatingCaches(touching: allIDs) {
            let plans = try detachPlans(deleting: op)
            // The fills first: an instance a surviving fill writes is detached in place,
            // by an override on the ref that writes it, then the connector ends into it
            // follow it to the copy.
            let fills = fillDetaches(deleting: op, besides: plans)
            let detached = try detachingBeforeRemoval(plans: plans, fills: fills)

            removeSubtree(op.nodeID)
            return detached
        }
    }

    /// Takes a node and everything under it out of the flat store, whatever points at
    /// them. Call it inside a cache invalidation of the subtree.
    ///
    /// - Parameter nodeID: The node.
    func removeSubtree(_ nodeID: String) {
        let allIDs = descendantIDs(of: nodeID)
        invalidatingLayout(structurallyTouching: allIDs + [parents[nodeID]].compactMap(\.self)) {
            // Remove from parent or page. A parent left with no children keeps its
            // declared empty array, so the file says `"children": []` as it would
            // have had it been written that way.
            if let parentID = parents[nodeID] {
                children[parentID]?.removeAll { $0 == nodeID }
            } else {
                removeRoot(nodeID)
            }

            // Remove all nodes and update the registry
            for id in allIDs {
                componentRegistry[id] = nil
                nodes[id] = nil
                children[id] = nil
                parents[id] = nil
            }
        }
    }

    /// Applies an ``EditOperation/DetachRef`` operation.
    ///
    /// Expands the ref node one level — its overrides baked in, the instances nested in
    /// it left as instances carrying the overrides it made inside them — derives compact
    /// IDs for all expanded nodes, removes the ref, inserts the expanded subtree at the
    /// same position, and rewrites every connector end that named the instance or a node
    /// inside it to its new id.
    ///
    /// - Parameter op: The detach operation parameters.
    /// - Throws: ``EditingError/nodeNotFound(id:)`` or ``EditingError/notARefNode(id:)``.
    internal func applyDetachRef(_ op: EditOperation.DetachRef) throws {
        _ = try detachRef(op)
    }

    /// Detaches a ref node, returning detailed results.
    ///
    /// A reusable `ref` stays a component under its own id: its copy takes new ids, and
    /// the keys that reached the copied nodes through it move with them
    /// (``DetachResult/rootNodeID`` is then the ref's id).
    ///
    /// The instances nested in the detached one stay instances, linked to their
    /// components: an override the instance made on one of them is baked onto its `ref`,
    /// and one on a node inside it is re-rooted into its `descendants` (`badge/pip` on
    /// the instance becomes `pip` on the copy of `badge`).
    ///
    /// Use this overload when you need the ``DetachResult`` (e.g. to construct
    /// undo operations for the expanded subtree). The ids the expansion takes are
    /// derived, not drawn — see ``SubtreeIDPlan/detaching(_:refID:replica:avoiding:)`` — so the
    /// same document detaches to the same ids, and ``prepareInverse(of:)`` can name them
    /// before the detach runs.
    ///
    /// - Parameter op: The detach operation parameters.
    /// - Returns: The ID mapping and new root node ID.
    /// - Throws: ``EditingError/nodeNotFound(id:)`` or ``EditingError/notARefNode(id:)``.
    func detachRef(_ op: EditOperation.DetachRef) throws -> DetachResult {
        guard let plan = try detachPlans(for: [op.refNodeID]).first else {
            throw EditingError.notARefNode(id: op.refNodeID)
        }
        return try detachRef(plan)
    }
}

extension EditableDocument {
    /// The detaches a detaching delete makes before it removes anything, all or none:
    /// each slot fill rewritten, the connector ends into those instances, then each
    /// stored instance.
    ///
    /// - Parameters:
    ///   - plans: The stored detaches.
    ///   - fills: The slot-fill detaches.
    /// - Returns: One result per stored instance detached.
    /// - Throws: Whatever a step throws, the document unchanged.
    func detachingBeforeRemoval(plans: [PlannedDetach], fills: [PlannedFillDetach]) throws -> [DetachResult] {
        guard !plans.isEmpty || !fills.isEmpty else { return [] }
        let rewrites = connectorRewrites(for: fills)
        // Read while the fills still name the instances they write, and applied first, so
        // that a fill's own override lands on top.
        let rekeys = keyRewrites(for: [], fills: fills)
        return try allOrNothing {
            for rekey in rekeys {
                try apply(rekey)
            }
            for fill in fills {
                try apply(.overrideDescendant(fill.override))
            }
            for rewrite in rewrites {
                try apply(rewrite)
            }
            return try plans.map { try detachRef($0) }
        }
    }

    /// Carries out one planned detach, then rewrites the connector ends that named the
    /// instance or a node inside it to the detached copy (``connectorRewrites(for:)``).
    ///
    /// - Parameter plan: The detach, from ``detachPlans(for:)``.
    /// - Returns: The ID mapping and new root node ID.
    /// - Throws: ``EditingError/nodeNotFound(id:)`` or ``EditingError/notARefNode(id:)``.
    func detachRef(_ plan: PlannedDetach) throws -> DetachResult {
        try requireRef(plan.refID)
        let rewrites = referenceRewrites(for: plan)
        return try allOrNothing {
            if case let .component(rekey) = plan.form {
                for step in try componentDetachSteps(of: plan, rekey: rekey) + rewrites {
                    try apply(step)
                }
                return DetachResult(idMapping: plan.idMapping, rootNodeID: plan.refID)
            }

            // The subjects are every node the detach removes and every one it inserts: the
            // inserted expansion holds the instances nested in the detached one, which the
            // referrer index has to learn. The ref among them drops its expansion entry.
            let subjects = descendantIDs(of: plan.refID) + collectInsertedIDs(in: plan.subtree)
            let result = try invalidatingCaches(touching: subjects) {
                try detachingRef(plan)
            }
            for rewrite in rewrites {
                try apply(rewrite)
            }
            return result
        }
    }

    /// The detach itself, wrapped by ``detachRef(_:)-(PlannedDetach)``'s cache rule.
    ///
    /// - Parameter plan: The detach, from ``detachPlans(for:)``.
    /// - Returns: The ID mapping and new root node ID.
    /// - Throws: Whatever inserting the expansion throws.
    private func detachingRef(_ plan: PlannedDetach) throws -> DetachResult {
        let refID = plan.refID
        let parentID = parents[refID]
        let index: Int? = if let parentID {
            children[parentID]?.firstIndex(of: refID)
        } else {
            rootPosition(of: refID)?.index
        }
        let page = rootPages[refID]

        // Delete the ref node (without using applyDelete to avoid the "not found" recursion)
        for id in descendantIDs(of: refID) {
            componentRegistry[id] = nil
            nodes[id] = nil
            children[id] = nil
            parents[id] = nil
        }
        if let parentID {
            children[parentID]?.removeAll { $0 == refID }
        } else {
            removeRoot(refID)
        }

        // Insert the expanded subtree at the same position
        try applyInsert(EditOperation.InsertNode(node: plan.subtree, parentID: parentID, index: index, pageID: page))

        _layoutCache?.invalidateAll()

        return DetachResult(idMapping: plan.idMapping, rootNodeID: plan.subtree.id)
    }
}
