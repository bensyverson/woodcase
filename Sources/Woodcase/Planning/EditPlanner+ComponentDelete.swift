//
//  EditPlanner+ComponentDelete.swift
//  Woodcase
//

import Foundation

public extension EditPlanner {
    /// Plans deleting nodes, with what to do about the components among them, or inside
    /// them, that are used elsewhere: the three choices of a delete dialog.
    ///
    /// - ``ComponentDisposition/refuse`` is ``planDelete(nodeIDs:in:)``: applying it is
    ///   refused when it would strand an instance.
    /// - ``ComponentDisposition/detach`` turns every instance left outside into a
    ///   standalone copy, those of a component the deleted nodes hold included.
    /// - ``ComponentDisposition/move`` first moves each component still used outside to
    ///   the top level of the first page, with any component it uses that the delete would
    ///   remove, placed clear of the boards there. A node that is itself such a component
    ///   is moved and so not deleted; one already at the top of the first page is refused.
    ///
    /// Ask ``EditableDocument/strandedInstances(deleting:)`` whether there is a question
    /// to put at all. The whole plan is one edit, so one undo takes it back.
    ///
    /// - Parameters:
    ///   - nodeIDs: The nodes to delete, as ``planDelete(nodeIDs:in:)`` takes them.
    ///   - components: What to do about components used elsewhere.
    ///   - document: The document, as it stands.
    ///   - layout: The layout of `document` as it stands.
    ///   - theme: The theme axes the canvas is drawn under, which the detaches place an
    ///     instance of a variants set under; the default theme when empty.
    /// - Returns: The plan.
    /// - Throws: ``EditRefusal`` naming why nothing should be written.
    static func planDelete(
        nodeIDs: [String], components: ComponentDisposition, in document: EditableDocument, layout: PenLayoutState,
        theme: [String: String] = [:]
    ) throws(EditRefusal) -> DeletionPlan {
        try planDelete(nodeIDs: nodeIDs, components: components, in: document, theme: theme) { layout }
    }

    /// Plans deleting a page and every board on it, with what to do about the components
    /// on it that are used on other pages.
    ///
    /// The connectors elsewhere that end on what the page holds go too. Under
    /// ``ComponentDisposition/move`` the components used elsewhere go to the top level of
    /// the first page left, placed clear of its boards.
    ///
    /// - Parameters:
    ///   - pageID: The page.
    ///   - components: What to do about components used elsewhere; ask
    ///     ``EditableDocument/strandedInstances(deletingPage:)`` whether any are.
    ///   - document: The document, as it stands.
    ///   - layout: The layout of `document` as it stands.
    ///   - theme: The theme axes the canvas is drawn under; see
    ///     ``planDelete(nodeIDs:components:in:layout:theme:)``.
    /// - Returns: The plan, its ``DeletionPlan/nodeIDs`` empty.
    /// - Throws: ``EditRefusal`` for the only page, a page the document does not hold,
    ///   and a page holding a locked node.
    static func planDeletePage(
        _ pageID: String, components: ComponentDisposition, in document: EditableDocument, layout: PenLayoutState,
        theme: [String: String] = [:]
    ) throws(EditRefusal) -> DeletionPlan {
        try planDeletePage(pageID, components: components, in: document, theme: theme) { layout }
    }
}

extension EditPlanner {
    /// ``planDelete(nodeIDs:components:in:layout:)``, laying the document out only when
    /// there are components to move.
    static func planDelete(
        nodeIDs: [String], components: ComponentDisposition, in document: EditableDocument,
        theme: [String: String] = [:], measuring layout: () -> PenLayoutState
    ) throws(EditRefusal) -> DeletionPlan {
        guard components != .refuse else { return try planDelete(nodeIDs: nodeIDs, in: document) }
        // The lock is asked of the finished plan: what a move takes out of the way first
        // is not removed.
        return try lockChecked(in: document, operations: \.operations) { () throws(EditRefusal) -> DeletionPlan in
            let plain = try deletionPlan(nodeIDs: nodeIDs, in: document)
            let slotted = plain.nodeIDs.filter { document.node(id: $0) == nil }
            // Slot content holds no stored component, so there is nothing to ask about.
            guard slotted.count < plain.nodeIDs.count else { return plain }
            guard !slotted.isEmpty else {
                return try choosing(components, for: plain, in: document, theme: theme, measuring: layout)
            }
            return try deletingSlotContentFirst(
                slotted, then: plain.nodeIDs.filter { !slotted.contains($0) }, components, in: document,
                theme: theme, measuring: layout
            )
        }
    }

    /// ``planDeletePage(_:components:in:layout:)``, laying the document out only when
    /// there are components to move.
    static func planDeletePage(
        _ pageID: String, components: ComponentDisposition, in document: EditableDocument,
        theme: [String: String] = [:], measuring layout: () -> PenLayoutState
    ) throws(EditRefusal) -> DeletionPlan {
        try lockChecked(in: document, operations: \.operations) { () throws(EditRefusal) -> DeletionPlan in
            _ = try requiredPage(pageID, in: document)
            guard let landing = document.pages.first(where: { $0.id != pageID })?.id else {
                throw EditRefusal(EditingError.lastPage(id: pageID), address: pageID, in: document)
            }
            let roots = document.rootIDs(onPage: pageID)
            let movers = components == .move ? document.componentsToKeep(removing: roots) : []
            let rescue = rescuing(movers, to: landing, in: document, measuring: layout)
            let gone = Set(roots.flatMap(document.descendantIDs(of:))).subtracting(rescue.moved)
            var connectors = connectorIDs(attachedTo: gone, in: document).filter { !rescue.carried.contains($0) }
            var detached: [String] = []
            var stranded: [EditOperation] = []
            if components == .detach {
                let effects = try detachEffects(removing: gone, taking: connectors, address: pageID, in: document, theme: theme)
                detached = effects.instances
                connectors.removeAll(where: effects.kept.contains)
            }
            let page = EditOperation.deletePage(EditOperation.DeletePage(
                pageID: pageID, instances: components == .detach ? .detach : .refuse
            ))
            if components == .detach {
                stranded = try themedDetaches(before: [page], after: rescue.operations, theme: theme, in: document)
            }
            return DeletionPlan(
                operations: rescue.operations + stranded + connectors.map(deletion(of:)) + [page],
                nodeIDs: [], connectorIDs: connectors,
                movedComponentIDs: movers, detachedInstanceIDs: detached,
                placed: rescue.placed,
                splitConnectorIDs: rescue.split.filter { !gone.contains($0) && !connectors.contains($0) }
            )
        }
    }
}

private extension EditPlanner {
    /// What a plain delete of stored nodes becomes under a choice about components.
    static func choosing(
        _ components: ComponentDisposition, for plain: DeletionPlan, in document: EditableDocument,
        theme: [String: String] = [:], measuring layout: () -> PenLayoutState
    ) throws(EditRefusal) -> DeletionPlan {
        switch components {
        case .refuse:
            plain
        case .detach:
            try detaching(plain, in: document, theme: theme)
        case .move:
            try moving(plain, in: document, measuring: layout)
        }
    }

    /// A delete of slot content and stored nodes together: the slot content first, as
    /// nothing in it is asked about, then the stored nodes, planned against the document
    /// that leaves, so an instance the slot content takes with it is none of theirs.
    static func deletingSlotContentFirst(
        _ slotted: [String], then stored: [String], _ components: ComponentDisposition,
        in document: EditableDocument, theme: [String: String] = [:], measuring layout: () -> PenLayoutState
    ) throws(EditRefusal) -> DeletionPlan {
        let first = try deletionPlan(nodeIDs: slotted, in: document)
        let after: EditableDocument
        do {
            after = if let peer = document.crdtDocument?.peerID {
                EditableDocument(from: document.materialize(), peerID: peer)
            } else {
                EditableDocument(from: document.materialize())
            }
            for operation in first.operations {
                try after.apply(operation)
            }
        } catch {
            throw EditRefusal(error, address: slotted.first ?? "", in: document)
        }
        // A stored node keeps its id and its drawn size through a slot's rewrite, so the
        // caller's layout still measures what moves.
        var rest = try choosing(
            components, for: deletionPlan(nodeIDs: stored, in: after), in: after, theme: theme, measuring: layout
        )
        rest.operations = first.operations + rest.operations
        rest.nodeIDs = first.nodeIDs + rest.nodeIDs
        rest.connectorIDs = first.connectorIDs + rest.connectorIDs
        return rest
    }

    /// The components moved out of a delete's way.
    struct Rescue {
        /// The moves, any kept sizes, the connectors that follow and the new places.
        var operations: [EditOperation] = []
        /// Every node that moves, descendants included.
        var moved: Set<String> = []
        /// The connectors that follow the components to their page.
        var carried: Set<String> = []
        /// The moved components given a new place, as they will be.
        var placed: [PenNode] = []
        /// The connectors the moves leave joining two pages.
        var split: [String] = []
    }

    /// Moves components to the top level of a page.
    static func rescuing(
        _ movers: [String], to pageID: String, in document: EditableDocument, measuring: () -> PenLayoutState
    ) -> Rescue {
        // One already a board of that page stays as it is.
        let leaving = movers.filter { document.parentID(of: $0) != nil || document.pageID(containing: $0) != pageID }
        var rescue = Rescue(moved: Set(movers.flatMap(document.descendantIDs(of:))))
        guard !leaving.isEmpty else { return rescue }
        let layout = measuring()
        for id in leaving {
            rescue.operations.append(.moveNode(EditOperation.MoveNode(nodeID: id, newParentID: nil, pageID: pageID)))
            rescue.operations += keptSizes(movingNode: id, into: nil, in: document) { layout }
        }
        let crossing = pageCrossing(
            of: leaving, to: pageID, asBoards: true, in: document,
            measured: drawnSizes(of: leaving, in: document, layout: layout)
        )
        rescue.operations += crossing.operations
        rescue.carried = Set(crossing.operations.compactMap { operation in
            if case let .moveNode(move) = operation {
                move.nodeID
            } else {
                nil
            }
        })
        rescue.placed = crossing.placed.map(\.node)
        rescue.split = crossing.splitConnectorIDs
        return rescue
    }

    /// What detaching the instances a removal strands does: which they are, and which of
    /// the connectors the removal would take are kept, their ends moving to the copies.
    static func detachEffects(
        removing removed: Set<String>, taking connectors: [String], address: String, in document: EditableDocument,
        theme: [String: String] = [:]
    ) throws(EditRefusal) -> (instances: [String], kept: Set<String>) {
        let components = removed.filter { document.reusableComponent($0) != nil }.sorted()
        let stored = components.flatMap { document.instanceIDs(ofComponent: $0) }.filter { !removed.contains($0) }
        let inFills = document.appliedInstanceIDsInFills(of: Set(components), outside: removed)
        let fills = document.fillDetaches(of: Set(components), outside: removed, avoiding: document.idsInUse, theme: theme)
        do {
            let kept = try document.connectorsKept(connectors, detaching: stored, fills: fills, removing: removed, theme: theme)
            return (stored + inFills, kept)
        } catch {
            throw EditRefusal(error, address: address, in: document)
        }
    }

    /// A delete under ``ComponentDisposition/detach``: the instances of each node asked
    /// for detached first, one edit each, and the delete detaching whatever else it would
    /// strand — those of the components the nodes hold.
    static func detaching(
        _ plain: DeletionPlan, in document: EditableDocument, theme: [String: String] = [:]
    ) throws(EditRefusal) -> DeletionPlan {
        let targets = plain.nodeIDs
        let removed = Set(targets.flatMap(document.descendantIDs(of:)))
        let own = targets.flatMap { document.instanceIDs(ofComponent: $0) }.filter { !removed.contains($0) }
        // An instance a slot fill writes is no stored ref to detach: its fill is rewritten
        // with the instance detached in place, before the stored detaches.
        let fills = document.fillDetaches(of: Set(targets), outside: removed, avoiding: document.idsInUse, theme: theme)
        let effects = try detachEffects(
            removing: removed, taking: plain.connectorIDs, address: targets.first ?? "", in: document, theme: theme
        )
        // A fill detach is an override, which rewrites no connector itself: the ends into
        // the instances it detaches are rewritten after it, before the stored detaches,
        // which then read the rewritten ends.
        let first: [EditOperation] = document.fillDetachSteps(fills)
            + document.connectorRewrites(for: fills)
            + document.detachOrder(of: own).map { .detachRef(EditOperation.DetachRef(refNodeID: $0, theme: theme.isEmpty ? nil : theme)) }
        let connectors = plain.connectorIDs.filter { !effects.kept.contains($0) }
        let deletes = targets.map { target in
            EditOperation.deleteNode(EditOperation.DeleteNode(nodeID: target, instances: .detach))
        }
        let stranded = try themedDetaches(before: deletes, after: first, theme: theme, in: document)
        return DeletionPlan(
            operations: first + stranded + connectors.map(deletion(of:)) + deletes,
            nodeIDs: targets, connectorIDs: connectors, detachedInstanceIDs: effects.instances
        )
    }

    /// The detaches, under a theme, of every instance a run of deletes would strand, those
    /// written inside a slot fill included.
    ///
    /// A delete carries no theme, so the detach it makes when it applies places a copy
    /// under the default theme. Under a theme the planner detaches each stranded
    /// instance itself, ahead of the delete, so the delete finds none left. The deletes
    /// are played on a scratch copy in order, since an earlier one (or a detach's own
    /// copy, which holds nested instances of a component being removed) can strand more.
    ///
    /// - Parameters:
    ///   - deletes: The ``EditOperation/deleteNode(_:)`` and ``EditOperation/deletePage(_:)``
    ///     operations, each under ``EditOperation/DeleteNode/Instances/detach``.
    ///   - prefix: The operations that run before the detaches.
    ///   - theme: The theme axes the copies are placed under; none makes no detaches, as
    ///     the delete's own detach already places under the default theme.
    ///   - document: The document, as it stands.
    /// - Returns: The themed detaches, in order.
    static func themedDetaches(
        before deletes: [EditOperation], after prefix: [EditOperation], theme: [String: String],
        in document: EditableDocument
    ) throws(EditRefusal) -> [EditOperation] {
        guard !theme.isEmpty else { return [] }
        let address = deletes.compactMap { operation in
            switch operation {
            case let .deleteNode(op): op.nodeID
            case let .deletePage(op): op.pageID
            default: nil
            }
        }.first ?? ""
        do {
            let scratch = if let peer = document.crdtDocument?.peerID {
                EditableDocument(from: document.materialize(), peerID: peer)
            } else {
                EditableDocument(from: document.materialize())
            }
            for operation in prefix {
                try scratch.apply(operation)
            }
            var detaches: [EditOperation] = []
            for delete in deletes {
                // An instance a surviving fill writes is detached in place, by an override
                // on the ref that writes it, under the theme as well. The apply-time
                // detach then finds none, as for the stored instances.
                let doomed: [String] = switch delete {
                case let .deleteNode(op): scratch.descendantIDs(of: op.nodeID)
                case let .deletePage(op): scratch.rootIDs(onPage: op.pageID).flatMap(scratch.descendantIDs(of:))
                default: []
                }
                let fills = scratch.fillDetaches(removing: doomed, besides: [], theme: theme)
                for step in scratch.fillDetachSteps(fills) + scratch.connectorRewrites(for: fills) {
                    try scratch.apply(step)
                    detaches.append(step)
                }
                // A copy of an instance holds nested instances of a component the delete
                // removes, which strand in turn; a component that nests itself would not
                // end, so the rounds are bounded and the delete detaches what is left.
                for _ in 0 ..< 4 {
                    let stranded: [String] = switch delete {
                    case let .deleteNode(op):
                        try scratch.instancesToDetach(for: op)
                    case let .deletePage(op):
                        try scratch.instancesToDetach(
                            removing: Set(scratch.rootIDs(onPage: op.pageID).flatMap(scratch.descendantIDs(of:))),
                            target: nil, op.instances
                        )
                    default:
                        []
                    }
                    guard !stranded.isEmpty else { break }
                    for id in stranded {
                        let detach = EditOperation.detachRef(EditOperation.DetachRef(refNodeID: id, theme: theme))
                        try scratch.apply(detach)
                        detaches.append(detach)
                    }
                }
                try scratch.apply(delete)
            }
            return detaches
        } catch {
            throw EditRefusal(error, address: address, in: document)
        }
    }

    /// A delete under ``ComponentDisposition/move``.
    static func moving(
        _ plain: DeletionPlan, in document: EditableDocument, measuring: () -> PenLayoutState
    ) throws(EditRefusal) -> DeletionPlan {
        let targets = plain.nodeIDs
        let movers = document.componentsToKeep(removing: targets)
        guard !movers.isEmpty else { return plain }
        let landing = document.firstPageID
        if let stuck = targets.first(where: { id in
            movers.contains(id) && document.parentID(of: id) == nil && document.pageID(containing: id) == landing
        }) {
            throw EditRefusal(BatchError.componentStaysPut(path: document.namePath(of: stuck)), address: stuck, in: document)
        }
        let rescue = rescuing(movers, to: landing, in: document, measuring: measuring)
        let gone = Set(targets.flatMap(document.descendantIDs(of:))).subtracting(rescue.moved)
        let connectors = connectorIDs(attachedTo: gone, in: document).filter { !rescue.carried.contains($0) }
        let deleted = targets.filter { !movers.contains($0) }
        return DeletionPlan(
            operations: rescue.operations + connectors.map(deletion(of:)) + deleted.map(deletion(of:)),
            nodeIDs: deleted, connectorIDs: connectors, movedComponentIDs: movers,
            placed: rescue.placed,
            splitConnectorIDs: rescue.split.filter { !gone.contains($0) && !connectors.contains($0) }
        )
    }

    /// The plain delete of one node.
    static func deletion(of id: String) -> EditOperation {
        .deleteNode(EditOperation.DeleteNode(nodeID: id))
    }
}
