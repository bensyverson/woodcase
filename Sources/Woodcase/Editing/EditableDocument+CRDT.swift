//
//  EditableDocument+CRDT.swift
//  Woodcase
//

import Foundation

public extension EditableDocument {
    /// Applies a local editing operation, updating both the flat store and CRDT state.
    ///
    /// Call this instead of ``apply(_:)`` when in collaborative mode. The returned
    /// operations should be sent to other peers for convergence.
    ///
    /// The operation is checked against ``validate(_:)`` *before* the CRDT sees it.
    /// `CRDTDocument` is a class that mutates eagerly — an operation handed to
    /// `processLocal` has already been recorded in the log and is on its way to the
    /// peers — so a refusal that arrived any later would replicate the edit it
    /// refused. Refusing first is what keeps the two in step: nothing is logged,
    /// nothing is written, and the caller gets the same ``EditingError``
    /// ``apply(_:)`` throws.
    ///
    /// - Parameter operation: The local edit operation.
    /// - Returns: CRDT operations to replicate to other peers.
    /// - Throws: ``EditingError`` if the operation fails validation. An edit made of
    ///   several primitives that fails part way leaves the document as it was. A
    ///   document holding ``CRDTDocument/rootListID``, or an operation writing it,
    ///   throws ``EditingError/invalidNodeID(id:)``.
    func applyLocal(_ operation: EditOperation) throws -> [CRDTOperation] {
        guard let crdtDocument else {
            try apply(operation)
            return []
        }

        try refuseReservedID(in: operation)
        try validate(operation)

        // Detach has no CRDT primitive: it is planned once — derived ids and all —
        // and decomposed into the delete + insert both the CRDT and the flat store
        // process identically.
        if case let .detachRef(detachOp) = operation {
            guard let plan = try detachPlans(for: [detachOp.refNodeID], theme: detachOp.theme ?? [:]).first else { return [] }
            return try allOrNothing { try applyLocalDetachRef(plan) }
        }

        // Replace needs the same treatment for a different reason: the CRDT has no
        // whole-subtree primitive, so it is decomposed into the deletes, property
        // writes and inserts both peers already converge on.
        if case let .replaceSubtree(replaceOp) = operation {
            return try allOrNothing { try applyLocalReplaceSubtree(replaceOp) }
        }

        if case let .deletePage(deleteOp) = operation {
            return try allOrNothing { try applyLocalDeletePage(deleteOp) }
        }

        // A delete that strands instances under `.detach` is behavior, not a guard:
        // the instances have to be detached as their own primitives so both peers
        // generate the same ids. `validate(_:)` has already refused the delete if it
        // strands instances it is not allowed to detach.
        if case let .deleteNode(deleteOp) = operation {
            let plans = try detachPlans(deleting: deleteOp)
            let fills = fillDetaches(deleting: deleteOp, besides: plans)
            if !plans.isEmpty || !fills.isEmpty {
                return try allOrNothing { try applyLocalDetachingDelete(deleteOp, fills: fills, plans: plans) }
            }
        }

        // Asked before the replica takes the insert, after which the page reads as live.
        let keptPage: EditablePage? = if case let .insertPage(insert) = operation, isKeptPage(insert.page.id) {
            page(id: insert.page.id)
        } else {
            nil
        }
        let ops = crdtDocument.processLocal(operation: operation, document: self)

        if ops.isEmpty {
            // Nothing to replicate — a no-op edit, or a patch the CRDT declined to
            // encode. The flat store still runs it.
            try apply(operation)
            return []
        }

        // A remote batch settles only what it touches, which is exact while the flat
        // store agrees with the CRDT, so the edit's own footprint is settled here.
        var journal = FlatStoreJournal()
        journal.noteFootprint(of: operation, in: self)
        do {
            if let keptPage, case let .insertPage(insert) = operation {
                invalidatingCaches(touching: subjects(of: operation)) {
                    insertValidatedPage(insert, replacing: keptPage)
                }
            } else {
                try apply(operation)
            }
            settleChildListDeclarations(after: journal)
            settleLocalEdit(journal)
        } catch {
            // Unreachable while `validate(_:)` mirrors every guard `apply(_:)` enforces.
            // If one ever escapes it, the CRDT state is already mutated and replicated,
            // so the flat store is brought into line with it rather than left behind:
            // reconciliation handles parents, children and top-level order, but nodes created by
            // processLocal must be added explicitly.
            let created: [PenNode] = ops.compactMap { op in
                if case let .createNode(p) = op.payload {
                    p.node
                } else {
                    nil
                }
            }
            invalidatingCaches(touching: created.map(\.id)) {
                for node in created {
                    nodes[node.id] = node
                }
                reconcileChildrenWithParents()
            }
        }
        return ops
    }

    /// Carries out one planned detach in CRDT mode by decomposing it into primitives:
    /// the ref's delete, the expansion's insert, and a kind write per connector whose
    /// ends it renames (``connectorRewrites(for:)``).
    ///
    /// The plan was made once, with derived ids
    /// (``SubtreeIDPlan/detaching(_:refID:replica:avoiding:)``), so the CRDT and the flat
    /// store insert the same subtree, and the inverse prepared beforehand names it.
    ///
    /// - Parameter plan: The detach, from ``detachPlans(for:)``.
    /// - Returns: The CRDT operations to replicate, in application order.
    /// - Throws: Whatever the primitives throw.
    private func applyLocalDetachRef(_ plan: PlannedDetach) throws -> [CRDTOperation] {
        try requireRef(plan.refID)

        // Record the ref's position, then decompose into primitive operations.
        let parentID = parents[plan.refID]
        let index: Int? = if let parentID {
            children[parentID]?.firstIndex(of: plan.refID)
        } else {
            rootPosition(of: plan.refID)?.index
        }
        let page = rootPages[plan.refID]
        let deleteOp = EditOperation.deleteNode(EditOperation.DeleteNode(nodeID: plan.refID))
        let insertOp = EditOperation.insertNode(EditOperation.InsertNode(
            node: plan.subtree, parentID: parentID, index: index, pageID: page, origin: .carried
        ))

        // Process both through the normal applyLocal path, then the connector ends the
        // detach renames, so a peer receives them as part of the same change.
        let rewrites = referenceRewrites(for: plan)
        if case let .component(rekey) = plan.form {
            return try (componentDetachSteps(of: plan, rekey: rekey) + rewrites).flatMap { try applyLocal($0) }
        }
        var allOps = try applyLocal(deleteOp)
        try allOps.append(contentsOf: applyLocal(insertOp))
        for rewrite in rewrites {
            try allOps.append(contentsOf: applyLocal(rewrite))
        }
        return allOps
    }

    /// Handles a replace in CRDT mode by decomposing it into primitives.
    ///
    /// The CRDT replicates properties per path and structure per node; it has no
    /// operation for "this node is now that whole subtree". So a replace becomes the
    /// edits that add up to one: the old children go, the node's own common and kind
    /// data are written, and the new children are inserted in order. Every one of
    /// those is an operation both peers already converge on.
    ///
    /// The guards ran before any of it — ``applyLocal(_:)`` validates first — and the
    /// primitives run as a replay toward the state they passed
    /// (``replayingSettledState(_:)``), so the decomposition is not refused half way
    /// through for a state it only passes through.
    ///
    /// - Parameter op: The replacement.
    /// - Returns: The CRDT operations to replicate, in application order.
    /// - Throws: Whatever the primitives throw.
    private func applyLocalReplaceSubtree(_ op: EditOperation.ReplaceSubtree) throws -> [CRDTOperation] {
        try replayingSettledState { try applyReplacementSteps(op) }
    }

    /// The primitives a replace breaks into, in order.
    private func applyReplacementSteps(_ op: EditOperation.ReplaceSubtree) throws -> [CRDTOperation] {
        var ops: [CRDTOperation] = []
        for childID in children[op.node.id] ?? [] {
            ops += removeUnjudged(childID)
        }
        try ops.append(contentsOf: applyLocal(.updateCommon(EditOperation.UpdateCommon(
            nodeID: op.node.id, common: op.node.common
        ))))
        let declaration: EditOperation.UpdateKind.EmptyChildren? = op.node.kind.canHaveChildren
            ? (op.node.kind.declaredChildIDs == nil ? .absent : .declared)
            : nil
        try ops.append(contentsOf: applyLocal(.updateKind(EditOperation.UpdateKind(
            nodeID: op.node.id, kind: op.node.kind.withEmptyChildren(), emptyChildren: declaration
        ))))
        // Neither update carries extras: the node takes its replacement's, which is
        // the one local write the extras register ever sees.
        if let crdtDocument, nodes[op.node.id]?.extras != op.node.extras {
            ops.append(contentsOf: crdtDocument.processLocalSetExtras(nodeID: op.node.id, extras: op.node.extras))
            invalidatingCaches(touching: [op.node.id]) {
                nodes[op.node.id]?.extras = op.node.extras
            }
        }
        for (index, child) in op.node.kind.inlineChildren.enumerated() {
            try ops.append(contentsOf: applyLocal(.insertNode(EditOperation.InsertNode(
                node: child, parentID: op.node.id, index: index, pageID: nil
            ))))
        }
        return ops
    }

    /// Handles a detaching delete in CRDT mode by decomposing it into primitives.
    ///
    /// After the detaches (``applyLocalDetaches(plans:fills:)``) the component goes
    /// through an ordinary delete, which by then strands nothing the document draws — and
    /// would throw if it somehow still did. A fill under a spelling Pen drops stays as
    /// written (``EditOperation/DeleteNode/Instances/refuseDrawn``).
    private func applyLocalDetachingDelete(
        _ op: EditOperation.DeleteNode,
        fills: [PlannedFillDetach],
        plans: [PlannedDetach]
    ) throws -> [CRDTOperation] {
        var ops = try applyLocalDetaches(plans: plans, fills: fills)
        var plainDelete = op
        plainDelete.instances = .refuseDrawn
        try ops.append(contentsOf: applyLocal(.deleteNode(plainDelete)))
        return ops
    }
}

extension EditableDocument {
    /// The detaches a detaching delete makes first, as primitives.
    ///
    /// Each slot fill that writes a stranded instance is rewritten first, as an ordinary
    /// override (``fillDetaches(deleting:besides:)``), and the connector ends into the
    /// instances it detaches with a kind write each. Each stranded stored instance
    /// then goes through `applyLocalDetachRef`, the same planned path
    /// a plain detach uses, so both peers see the same ids — the ones
    /// ``prepareInverse(of:)`` named.
    ///
    /// - Parameters:
    ///   - plans: The stored detaches.
    ///   - fills: The slot-fill detaches.
    /// - Returns: The operations to replicate.
    /// - Throws: Whatever a step throws.
    func applyLocalDetaches(plans: [PlannedDetach], fills: [PlannedFillDetach]) throws -> [CRDTOperation] {
        var ops: [CRDTOperation] = []
        for step in fillDetachSteps(fills) + connectorRewrites(for: fills) {
            try ops.append(contentsOf: applyLocal(step))
        }
        for plan in plans {
            try ops.append(contentsOf: applyLocalDetachRef(plan))
        }
        return ops
    }
}
