//
//  DocumentSession+Local.swift
//  Woodcase
//

import Foundation

extension DocumentSession {
    /// Applies the author's own edit, all of it or none of it.
    ///
    /// Each operation is normalized, keyed and given its granular inverse against the
    /// document as it stands, then applied — through the CRDT in collaborative mode.
    /// If one fails, the ones already applied are undone in reverse before the error is
    /// rethrown, and nothing is stamped, journaled or numbered.
    ///
    /// In collaborative mode the CRDT must forget the refused edit too: its operations
    /// were never broadcast, so unwinding through the CRDT would log forward and
    /// compensating operations no peer receives, leaving gaps in this replica's clock
    /// and letting a concurrent remote write land on different sides of them here and
    /// there. So a multi-operation edit captures the CRDT state first and, on failure,
    /// unwinds the flat store alone and restores that state. A single operation needs
    /// no capture: ``EditableDocument/applyLocal(_:)`` refuses before the CRDT sees it.
    ///
    /// The edit is held to the lock rule before anything is applied, however it was
    /// built (``EditPlanner/refuseLockedWrites(_:in:)``): only the author's own edits are,
    /// since undo, redo, file merges and remote operations must apply as they stand for
    /// replicas to converge.
    ///
    /// - Parameters:
    ///   - edit: The edit.
    ///   - exemptRootID: The root of a subtree this author made a moment ago, in an
    ///     earlier change of the same unit of work, whose own locks the edit may write
    ///     through: a `cp` line's assignments into the copy it just made, which is
    ///     locked when its source is. `nil` exempts nothing.
    /// - Returns: The committed change.
    /// - Throws: The ``EditingError`` of the revision check or of the operation that
    ///   failed, or ``EditRefusal`` with ``EditRefusal/Code/nodeLocked`` for a write a
    ///   lock refuses.
    func commitLocal(_ edit: LocalEdit, exemptingLocksInside exemptRootID: String? = nil) throws -> CommittedChange {
        try checkExpectedRevisions(edit.expecting)
        try refuseLockedWrites(edit.operations, exemptingInside: exemptRootID)
        guard !edit.operations.isEmpty else { return emptyChange(origin: .local) }

        let crdtBefore = edit.operations.count > 1 ? document.crdtDocument?.snapshot() : nil
        var pending = pendingChange(activityKind: edit.activityKind)
        do {
            for operation in edit.operations {
                try apply(operation, into: &pending)
            }
        } catch {
            abandon(pending, restoring: crdtBefore)
            throw error
        }

        var change = commit(pending, origin: .local, isUndoable: edit.undoGroup != .none)
        change.undoEffect = history.record(UndoEntry(undoing: change.applied, at: change.sequence), group: edit.undoGroup)
        return change
    }

    /// Applies one operation as part of a change, recording what it did.
    ///
    /// The operation is normalized, keyed and given its granular inverse against the
    /// document as it stands, then applied — through the CRDT in collaborative mode.
    ///
    /// - Parameters:
    ///   - operation: The operation.
    ///   - pending: The change it is part of.
    /// - Throws: The ``EditingError`` that refused the operation, before any write.
    func apply(_ operation: EditOperation, into pending: inout PendingChange) throws {
        let forward = operation.normalized(in: document)
        // What the activity row records: the operation as submitted, with the page it
        // means named, since "first page" changes under a page move.
        let submitted = operation.namingPage(in: document)
        let operationKeys = try ChangeKey.keys(of: forward, in: document)
        let inverse = try document.granularInverse(of: forward)
        let probe = ChangeInvalidation.Probe(operation: forward, keys: operationKeys, in: document)
        let touched = document.activitySubjects(of: forward)
        let pathsBefore = touched.map(document.activityPath(of:))
        // The revision the row starts from: the change's previous row produced it, so
        // only a change's first logged operation folds the document for it.
        let parent = pending.logsActivity && file != nil
            ? pending.activity.last?.revision ?? document.documentRevision
            : nil

        pending.broadcast += try applyThroughCRDT(forward)

        pending.applied.append(AppliedOperation(forward: forward, inverse: inverse))
        pending.keys += operationKeys
        pending.invalidation.formUnion(probe.invalidation(after: document))
        if pending.logsActivity, let event = activityEvent(
            for: forward,
            as: submitted,
            inverse: inverse,
            kind: pending.activityKind,
            nodes: touched,
            pathsBefore: pathsBefore,
            batch: pending.batch,
            parent: parent
        ) {
            pending.activity.append(event)
        }
    }

    /// Takes back a change that failed part-way, leaving the session as it was.
    ///
    /// - Parameters:
    ///   - pending: The change, as far as it got.
    ///   - crdtBefore: The CRDT state captured before the change, to restore instead of
    ///     unwinding through the CRDT; `nil` to unwind through the same path that
    ///     applied the operations.
    func abandon(_ pending: PendingChange, restoring crdtBefore: CRDTSnapshot?) {
        if let crdtBefore, let crdt = document.crdtDocument {
            unwindFlatStore(pending.applied)
            crdt.restore(crdtBefore)
        } else {
            unwind(pending.applied)
        }
    }

    /// Numbers, stamps and describes a change that applied in full.
    ///
    /// - Parameters:
    ///   - pending: The change.
    ///   - origin: Where it came from.
    ///   - isUndoable: Whether it joined the author's undo history.
    ///   - kept: Other authors' work an undo or redo left in place.
    ///   - writer: Who made the change, when not the session's author: a file's writer.
    ///   - isDirtying: Whether the change leaves the document differing from its file.
    ///   - conflicts: What a file merge resolved by keeping the local side.
    /// - Returns: The committed change.
    func commit(
        _ pending: PendingChange,
        origin: SessionOrigin.Kind,
        isUndoable: Bool,
        kept: [KeptChange] = [],
        by writer: Author? = nil,
        isDirtying: Bool = true,
        conflicts: [MergeConflict] = []
    ) -> CommittedChange {
        let writer = writer ?? author
        sequence += 1
        lastDirtyingSequence = sequence
        ledger.stamp(pending.keys, by: writer, at: sequence)
        return CommittedChange(
            origin: origin,
            author: writer,
            applied: pending.applied,
            invalidation: pending.invalidation,
            sequence: sequence,
            documentRevision: document.documentRevision,
            activity: pending.activity,
            broadcast: pending.broadcast,
            isUndoable: isUndoable,
            isDirtying: isDirtying,
            kept: kept,
            conflicts: conflicts
        )
    }

    /// Applies one operation to the document, through its CRDT when there is one.
    ///
    /// - Parameter operation: The operation.
    /// - Returns: The CRDT operations to broadcast; empty outside collaborative mode.
    /// - Throws: The ``EditingError`` that refused the operation, before any write.
    func applyThroughCRDT(_ operation: EditOperation) throws -> [CRDTOperation] {
        if document.crdtDocument != nil {
            return try document.applyLocal(operation)
        }
        try document.apply(operation)
        return []
    }

    /// Takes back applied operations, newest first, through the same path that applied
    /// them.
    ///
    /// Each inverse was captured before its operation and is exact against the state
    /// that operation left, so an inverse that fails here is a bug in the inverse, not a
    /// condition to recover from; the rest still run, to get as close as possible.
    ///
    /// - Parameter applied: The operations to take back, in the order they were applied.
    /// - Returns: The CRDT operations the unwind generated, which collaborators need to
    ///   converge on the restored state.
    @discardableResult
    func unwind(_ applied: [AppliedOperation]) -> [CRDTOperation] {
        var broadcast: [CRDTOperation] = []
        document.allowingComponentLoops {
            for operation in applied.reversed() {
                for step in operation.inverse {
                    if let ops = try? applyThroughCRDT(step.resolved(in: document)) {
                        broadcast += ops
                    }
                }
            }
        }
        return broadcast
    }

    /// Takes back applied operations, newest first, in the flat store alone, leaving the
    /// CRDT state for the caller to restore.
    ///
    /// - Parameter applied: The operations to take back, in the order they were applied.
    private func unwindFlatStore(_ applied: [AppliedOperation]) {
        document.allowingComponentLoops {
            for operation in applied.reversed() {
                for step in operation.inverse {
                    try? document.apply(step.resolved(in: document))
                }
            }
        }
    }

    /// Refuses a local edit that writes a locked node, unless the lock that refuses it
    /// is inside `exemptRootID`.
    ///
    /// - Parameters:
    ///   - operations: The edit's operations.
    ///   - exemptRootID: The root of a subtree whose own locks do not refuse, or `nil`.
    /// - Throws: ``EditRefusal`` with ``EditRefusal/Code/nodeLocked``.
    private func refuseLockedWrites(_ operations: [EditOperation], exemptingInside exemptRootID: String?) throws(EditRefusal) {
        guard let exemptRootID else {
            try EditPlanner.refuseLockedWrites(operations, in: document)
            return
        }
        let exempt = Set(document.descendantIDs(of: exemptRootID))
        for operation in operations {
            do {
                try EditPlanner.refuseLockedWrites([operation], in: document)
            } catch {
                guard case let .nodeLocked(_, lockedNodeID, _)? = error.detail, exempt.contains(lockedNodeID) else {
                    throw error
                }
            }
        }
    }

    /// Refuses an edit whose author saw a different version of a node than the
    /// document now holds.
    private func checkExpectedRevisions(_ expecting: [String: String]) throws {
        for (nodeID, expected) in expecting.sorted(by: { $0.key < $1.key }) {
            guard let actual = document.revision(of: nodeID) else {
                throw EditingError.nodeNotFound(id: nodeID)
            }
            guard actual == expected else {
                throw EditingError.revisionConflict(nodeID: nodeID, expected: expected, actual: actual)
            }
        }
    }

    /// A change about to be built, its activity events sharing the session's batch id
    /// when it has one.
    ///
    /// - Parameter activityKind: The verb every event is labeled with, or `nil` to label
    ///   each by its operation.
    /// - Returns: The empty change.
    func pendingChange(activityKind: ActivityEvent.Kind?) -> PendingChange {
        PendingChange(batch: activityBatch ?? UUID().uuidString, activityKind: activityKind)
    }

    /// The activity event for one applied operation, or `nil` for a session with no
    /// file to attribute it to.
    ///
    /// Each name path is read from whichever side of the edit still has its node: after
    /// it for a node that survived, before it for one the operation removed. The row's
    /// `forward` is the operation as submitted, not normalized, so a reader sees what
    /// the writer asked for; its `parent` is the revision before the operation.
    private func activityEvent(
        for operation: EditOperation,
        as submitted: EditOperation,
        inverse: [GuardedInverse],
        kind: ActivityEvent.Kind?,
        nodes: [String],
        pathsBefore: [String],
        batch: String,
        parent: String?
    ) -> ActivityEvent? {
        guard let file else { return nil }
        let paths = zip(nodes, pathsBefore).map { nodeID, before in
            document.isIDInUse(nodeID) ? document.activityPath(of: nodeID) : before
        }
        return ActivityEvent(
            time: Date(),
            identity: author.name,
            file: file,
            op: kind ?? ActivityEvent.Kind(operation),
            nodes: nodes,
            paths: paths,
            inverse: inverse.map(\.operation),
            forward: [submitted],
            revision: document.documentRevision,
            batch: batch,
            parent: parent
        )
    }

    /// A change that applied nothing: it keeps the current sequence and dirties nothing.
    ///
    /// - Parameters:
    ///   - origin: Where the change came from.
    ///   - kept: Other authors' work an undo or redo left in place instead.
    ///   - undoEffect: What the change did to the undo stacks: an undo whose every step
    ///     was kept still consumed its entry.
    /// - Returns: The change.
    func emptyChange(
        origin: SessionOrigin.Kind,
        kept: [KeptChange] = [],
        undoEffect: CommittedChange.UndoEffect = []
    ) -> CommittedChange {
        CommittedChange(
            origin: origin,
            author: author,
            applied: [],
            invalidation: ChangeInvalidation(),
            sequence: sequence,
            documentRevision: document.documentRevision,
            isUndoable: false,
            isDirtying: false,
            kept: kept,
            undoEffect: undoEffect
        )
    }
}
