//
//  EditPlanner+Locks.swift
//  Woodcase
//

import Foundation

public extension EditPlanner {
    /// Refuses a plan that writes a locked node: one that changes a locked node or a node
    /// inside one, adds into one, or removes one — unless the write changes nothing but
    /// its ``LockExemptProperty`` values.
    ///
    /// The lock rule, in one place (Ben's ruling of 2026-10-28). Every planner that
    /// returns edits asks it of the edits it planned, the batch applier of every line, and
    /// ``DocumentSession/submit(_:)`` of every local edit, however it was built — so the
    /// CLI, a batch, a script and an editor refuse the same writes. An editor asks it
    /// itself only to know ahead, before it starts a gesture.
    /// Judged per ``EditOperation``, against the document as it stands, except that a
    /// removal reads where the earlier edits of the list put what they move or insert:
    ///
    /// | Edit | Refused when |
    /// |---|---|
    /// | `setProperties`, `updateCommon`, `updateKind` | the node is locked or inside a locked node, and the edit changes more than its ``LockExemptProperty`` values |
    /// | `deleteNode`, `replaceSubtree` | the node is locked, inside a locked node, or holds one, one moved into it by the same list included; for a delete, not one the list has moved out of it first |
    /// | `moveNode` | the node is locked or inside a locked node, or its new parent is |
    /// | `insertNode` | the parent is locked or inside a locked node |
    /// | `overrideDescendant`, `overrideRoot`, `detachRef` | the instance is locked or inside a locked node |
    /// | `detachRef`, and a delete that detaches | it would move a key on a locked instance, one that reaches a `ref` detached inside a component |
    ///
    /// **Lock-exempt properties are always writable.** A write that changes only
    /// ``LockExemptProperty`` values — the lock itself, the default text style mark,
    /// visibility, the name — is planned on any node, so unlocking (`common.locked=false`),
    /// locking a node already locked or inside a locked one, renaming a locked layer, and
    /// moving the default text style mark
    /// are never refused. A write of what the node already holds changes nothing and is
    /// not refused either. There is no other way past a lock: a caller that means to write
    /// a locked node unlocks it first, as its own edit, so the activity log shows it.
    ///
    /// **Moving a node that holds a locked one is allowed**, as Figma moves a locked layer's
    /// parent: the locked node's own storage and its place in its parent are untouched.
    /// Deleting or replacing that node is not, because it would remove the locked node.
    ///
    /// The variables, themes and imports a locked node reads are not locked, nor is the
    /// component a locked instance shows; changing them changes what it draws.
    ///
    /// The rule holds an author's own edits. An undo, a redo, a file merge and a peer's
    /// CRDT write apply as they are, so peers converge whatever each one's lock said when
    /// the other wrote.
    ///
    /// ```swift
    /// let operations = try EditPlanner.routeWrites(["common.x": 40], at: target, in: document)
    /// try EditPlanner.refuseLockedWrites(operations, in: document)   // already asked; harmless twice
    /// ```
    ///
    /// - Parameters:
    ///   - operations: The edits a plan would submit.
    ///   - document: The document they will be applied to, as it stands. A node the edits
    ///     create is not in it, and so is not locked.
    /// - Throws: ``EditRefusal`` with ``EditRefusal/Code/nodeLocked`` for the first edit
    ///   the lock refuses; its ``EditRefusal/suggestion`` is the unlock, and its
    ///   ``EditRefusal/detail`` names the node to unlock.
    static func refuseLockedWrites(_ operations: [EditOperation], in document: EditableDocument) throws(EditRefusal) {
        do {
            try checkLocks(operations, in: document)
        } catch {
            if case let .nodeLocked(write) = error {
                throw EditRefusal(error, address: write.path, in: document)
            }
        }
    }
}

extension EditPlanner {
    /// ``refuseLockedWrites(_:in:)``, throwing the grammar's error, as the batch applier
    /// keys its messages and exit codes by it.
    ///
    /// - Parameters:
    ///   - operations: The edits a plan would submit.
    ///   - document: The document, as it stands.
    /// - Throws: ``BatchError/nodeLocked(_:)`` for the first edit the lock refuses.
    static func checkLocks(_ operations: [EditOperation], in document: EditableDocument) throws(BatchError) {
        var pending = PendingPlacements()
        for operation in operations {
            if let write = lockedWrite(operation, in: document, after: pending) {
                throw .nodeLocked(write)
            }
            pending.record(operation)
        }
    }

    /// Plans `body`, then refuses its edits if the lock does; the shape every public
    /// planner wraps its work in.
    ///
    /// - Parameters:
    ///   - document: The document, as it stands.
    ///   - operations: The edits of the plan `body` returns.
    ///   - body: The planning.
    /// - Returns: What `body` returned.
    /// - Throws: Whatever `body` throws, then ``EditRefusal/Code/nodeLocked``.
    static func lockChecked<Plan>(
        in document: EditableDocument,
        operations: (Plan) -> [EditOperation],
        _ body: () throws(EditRefusal) -> Plan
    ) throws(EditRefusal) -> Plan {
        let plan = try body()
        try refuseLockedWrites(operations(plan), in: document)
        return plan
    }
}

private extension EditPlanner {
    /// The write the lock refuses in one edit, or `nil` when it allows it.
    static func lockedWrite(
        _ operation: EditOperation, in document: EditableDocument, after pending: PendingPlacements
    ) -> LockedWrite? {
        switch operation {
        case let .insertNode(insert):
            insert.parentID.flatMap { written($0, in: document) }
        case let .deleteNode(delete):
            written(delete.nodeID, in: document)
                ?? removed(delete.nodeID, holding: pending.subtree(of: delete.nodeID, in: document), in: document)
                ?? (delete.instances == .detach ? detached(removing: [delete.nodeID], in: document) : nil)
                ?? (delete.instances == .detach
                    ? rekeyed(removing: [delete.nodeID], in: document) { try document.detachPlans(deleting: delete) }
                    : nil)
        case let .deletePage(delete):
            lockedPageDelete(delete, in: document, after: pending)
        case let .replaceSubtree(replace):
            written(replace.node.id, in: document) ?? removed(
                replace.node.id,
                holding: document.descendantIDs(of: replace.node.id)
                    + pending.subtree(of: replace.node.id, in: document),
                in: document
            )
        case let .moveNode(move):
            written(move.nodeID, in: document) ?? move.newParentID.flatMap { written($0, in: document) }
        case let .setProperties(set):
            written(set.nodeID, in: document) { node in try NodePropertyCodec.setting(set.properties, on: node) }
        case let .updateCommon(update):
            written(update.nodeID, in: document) { node in
                var patched = node
                patched.common = update.common
                return patched
            }
        case let .updateKind(update):
            written(update.nodeID, in: document) { node in
                var patched = node
                patched.kind = update.kind
                return patched
            }
        case let .overrideDescendant(override):
            written(override.refNodeID, in: document)
        case let .overrideRoot(override):
            written(override.refNodeID, in: document)
        case let .detachRef(detach):
            written(detach.refNodeID, in: document)
                ?? rekeyed(removing: [], in: document) { try document.detachPlans(for: [detach.refNodeID], theme: detach.theme ?? [:]) }
        case .addVariable, .updateVariable, .removeVariable, .addImport, .updateImport, .removeImport,
             .addThemeAxis, .updateThemeAxis, .removeThemeAxis, .setDocumentProperties,
             .insertPage, .movePage, .updatePage:
            nil
        }
    }

    /// The refusal of a write to `id`, when a lock covers it and the write, as `patch`
    /// makes it, changes more than the node's ``LockExemptProperty`` values.
    ///
    /// - Parameters:
    ///   - id: The node written.
    ///   - document: The document, as it stands.
    ///   - patch: The node as the write would leave it, for a property write; `nil` for
    ///     a write that always counts — a move, an insert, an override.
    static func written(
        _ id: String,
        in document: EditableDocument,
        patch: ((PenNode) throws -> PenNode)? = nil
    ) -> LockedWrite? {
        guard let lockedID = document.lockingNodeID(of: id) else { return nil }
        if let patch, let node = document.node(id: id), let patched = try? patch(node),
           LockExemptProperty.strippingAll(from: patched) == LockExemptProperty.strippingAll(from: node)
        {
            return nil
        }
        return LockedWrite(
            nodeID: id, path: document.namePath(of: id),
            lockedNodeID: lockedID, lockedPath: document.namePath(of: lockedID),
            relation: lockedID == id ? .isLocked : .insideLocked
        )
    }

    /// The refusal of a removal of `id`, when a locked node is inside it.
    ///
    /// - Parameters:
    ///   - id: The node removed.
    ///   - held: What the removal takes: `id` and everything under it.
    ///   - document: The document, as it stands.
    static func removed(_ id: String, holding held: [String], in document: EditableDocument) -> LockedWrite? {
        guard let lockedID = held.first(where: { $0 != id && document.node(id: $0)?.isLocked == true })
        else { return nil }
        return LockedWrite(
            nodeID: id, path: document.namePath(of: id),
            lockedNodeID: lockedID, lockedPath: document.namePath(of: lockedID),
            relation: .holdsLocked
        )
    }

    /// The write the lock refuses in a page delete: a page has no lock of its own, but
    /// it cannot take a locked node with it, nor rewrite a locked instance elsewhere.
    static func lockedPageDelete(
        _ delete: EditOperation.DeletePage, in document: EditableDocument, after pending: PendingPlacements
    ) -> LockedWrite? {
        let roots = document.rootIDs(onPage: delete.pageID)
        for id in roots {
            let held = document.descendantIDs(of: id) + pending.subtree(of: id, in: document)
            if let write = written(id, in: document) ?? removed(id, holding: held, in: document) {
                return write
            }
        }
        for id in pending.arrivals(onPage: delete.pageID) {
            if let write = written(id, in: document)
                ?? removed(id, holding: pending.subtree(of: id, in: document), in: document)
            {
                return write
            }
            if document.node(id: id)?.isLocked == true {
                return removed(delete.pageID, holding: [id], in: document)
            }
        }
        guard delete.instances == .detach else { return nil }
        return detached(removing: roots, in: document)
            ?? rekeyed(removing: roots, in: document) { try document.detachPlans(deletingPage: delete) }
    }

    /// The write the lock refuses among the keys detaches move on other instances: those
    /// of refs inside components, and of fills written in them.
    ///
    /// - Parameters:
    ///   - roots: The nodes a delete removes, whose own keys go with them.
    ///   - document: The document, as it stands.
    ///   - planning: The stored detaches. One that cannot be planned writes nothing, and
    ///     applying it is refused for its own reason.
    static func rekeyed(
        removing roots: [String], in document: EditableDocument,
        planning: () throws -> [EditableDocument.PlannedDetach]
    ) -> LockedWrite? {
        // A document with nothing locked is spared planning its detaches.
        guard document.nodes.values.contains(where: \.isLocked), let plans = try? planning() else { return nil }
        let ids = roots.flatMap(document.descendantIDs(of:))
        let fills = ids.isEmpty ? [] : document.fillDetaches(removing: ids, besides: plans)
        for ref in document.refsRekeyedFromOutside(by: plans, fills: fills, besides: Set(ids)) {
            if let write = written(ref.refID, in: document) {
                return write
            }
        }
        return nil
    }

    /// The write the lock refuses among the detaches a detaching delete makes: of each
    /// stored instance it would strand, and of each instance whose slot fill writes one.
    static func detached(removing roots: [String], in document: EditableDocument) -> LockedWrite? {
        let removed = Set(roots.flatMap(document.descendantIDs(of:)))
        let components = removed.filter { document.reusableComponent($0) != nil }.sorted()
        let rewritten = components.flatMap { document.instanceIDs(ofComponent: $0) }.filter { !removed.contains($0) }
            + document.appliedInstanceIDsInFills(of: Set(components), outside: removed)
        for address in rewritten {
            let ref = String(address.prefix { $0 != NodeAddress.separator })
            if let write = written(ref, in: document) {
                return write
            }
        }
        return nil
    }
}
