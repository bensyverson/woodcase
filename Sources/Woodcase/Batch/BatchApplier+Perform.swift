//
//  BatchApplier+Perform.swift
//  Woodcase
//

import Foundation

extension BatchApplier {
    /// Plans, guards and applies one line, rolling the line back if any edit in it fails.
    ///
    /// A line is the unit of both rollback and logging. Every edit is submitted to
    /// `session`, and a line that fails half way through rolls the session back to where
    /// the line began — the document, the ledger and the events its earlier edits
    /// recorded together, because those edits no longer exist.
    ///
    /// Every plan is held to the lock (``EditPlanner/refuseLockedWrites(_:in:)``) before it
    /// is applied: a line that writes a locked node fails like any other refused line.
    ///
    /// Almost every line is one plan, made before anything is written. A `cp` is the
    /// exception — it may make several copies, and the assignments *inside* a copy can
    /// only be resolved once that copy is in the document — so it plans as it goes; see
    /// ``performCopy(_:on:tags:undo:into:)``. The checkpoint spans the whole
    /// line either way, so a `cp` that fails on its fourth copy leaves the file exactly
    /// as it found it.
    ///
    /// - Parameters:
    ///   - operation: The line to apply.
    ///   - session: The session the line's edits are submitted to.
    ///   - tags: Tag name → node id, extended by a line that declares one.
    ///   - batchStart: The document's revision when the batch began, which a line's `rev`
    ///     may quote even after earlier lines of the batch have written.
    /// - Returns: What the line did: what it created, where it acted, and the edits
    ///   that undo it.
    /// - Throws: The ``EditingError`` or ``BatchError`` that refused it, with the
    ///   session restored to what it was before the line.
    static func perform(
        _ operation: BatchOperation,
        on session: DocumentSession,
        tags: inout [String: String],
        batchStart: String
    ) throws -> LineOutcome {
        let document = session.document
        let checkpoint = session.checkpoint()
        var undo: [[EditOperation]] = []
        var outcome = LineOutcome()

        do {
            switch operation {
            case let .cp(op):
                try performCopy(op, on: session, tags: tags, batchStart: batchStart, undo: &undo, into: &outcome)
            default:
                let plan = try plan(operation, in: document, tags: tags)
                try EditPlanner.checkLocks(plan.operations, in: document)
                try apply(plan, to: session, batchStart: batchStart, undo: &undo, into: &outcome)
                outcome.created = plan.createdRootID.map { [createdTree(rootID: $0, in: document)] } ?? []
                outcome.path = plan.actedOnID.map { id in
                    document.page(id: id) != nil ? document.pageSegment(for: id) : document.namePath(of: id)
                }
                outcome.id = plan.actedOnID
                outcome.node = plan.actedOnID.flatMap { document.node(id: $0) }
            }
        } catch {
            try session.rollback(to: checkpoint)
            throw error
        }

        outcome.inverse = undo.reversed().flatMap(\.self)
        if let tag = operation.declaredTag, let created = outcome.created.first {
            tags[tag] = created.id
        }
        return outcome
    }

    // MARK: - One plan

    /// Submits one plan's edits to the session as one change, capturing their inverses
    /// onto the line's undo stack.
    ///
    /// Rollback belongs to the *line*, not to the plan: a `cp` line is several plans,
    /// and a failure in the last of them must undo the first. So this throws and leaves
    /// the rolling back to ``perform(_:on:tags:)``, which holds the checkpoint. The
    /// plan's own edits land together or not at all, as any session change does.
    ///
    /// - Parameters:
    ///   - plan: The translated edits to apply.
    ///   - session: The session to submit them to.
    ///   - batchStart: The document's revision when the batch began.
    ///   - undo: The line's undo stack, extended with one entry per edit applied: the
    ///     session's granular inverse, as the log records it.
    ///   - outcome: The line's answer, extended with the plan's edits and divergences.
    ///   - copyRootID: The copy this line just made, when the plan writes inside it: its
    ///     own locks, copied from a locked source, do not refuse the line's assignments
    ///     (``DocumentSession/submit(_:exemptingLocksInside:)``). `nil` for every other plan.
    /// - Throws: ``BatchError/documentRevisionConflict(expected:actual:)`` when the plan
    ///   guards the document and it has moved, or whatever the session refuses the
    ///   edits with.
    static func apply(
        _ plan: BatchPlan,
        to session: DocumentSession,
        batchStart: String,
        undo: inout [[EditOperation]],
        into outcome: inout LineOutcome,
        insideCopy copyRootID: String? = nil
    ) throws {
        if let expected = plan.expectedDocumentRevision {
            let actual = session.document.documentRevision
            guard expected == actual || expected == batchStart else {
                throw BatchError.documentRevisionConflict(expected: expected, actual: actual)
            }
        }
        let edit = LocalEdit(
            operations: plan.operations,
            expecting: acceptingDocumentRevision(in: plan.expecting, of: session.document, batchStart: batchStart, into: &outcome)
        )
        let change = if let copyRootID {
            try session.submit(edit, exemptingLocksInside: copyRootID)
        } else {
            try session.submit(.local(edit))
        }
        undo += change.applied.map { $0.inverse.map(\.operation) }
        outcome.operations += plan.operations
        outcome.divergences += plan.divergences
        if let split = connectorsSplit(by: plan.operations, in: session.document) {
            outcome.divergences.append(split)
        }
    }

    /// Drops the expectations that quote the document's revision, noting each.
    ///
    /// A `rev` is a node's revision, but the document's revision is the token the
    /// `tree` header prints, so callers quote it. When it is the document's *current*
    /// revision, or the revision the batch started from, the write is right, only brittle,
    /// so it is let through with a ``RevisionHint``. The batch holds the file's lock, so
    /// its own earlier lines are not foreign writes; and a document that has been changed
    /// by anything else before the batch began no longer has the token as its starting
    /// revision, so it never passes. A stale one is left in the map: it matches no node,
    /// and the session refuses it as the conflict it is.
    ///
    /// - Parameters:
    ///   - expecting: The line's revisions to check, keyed by node id.
    ///   - document: The document as the line finds it.
    ///   - batchStart: The document's revision when the batch began.
    ///   - outcome: The line's answer, which collects the hints.
    /// - Returns: The expectations still to be checked against their nodes.
    private static func acceptingDocumentRevision(
        in expecting: [String: String],
        of document: EditableDocument,
        batchStart: String,
        into outcome: inout LineOutcome
    ) -> [String: String] {
        guard !expecting.isEmpty else { return expecting }
        let current = document.documentRevision
        return expecting.filter { nodeID, expected in
            guard expected == current || expected == batchStart,
                  let actual = document.revision(of: nodeID), actual != expected
            else {
                return true
            }
            outcome.revisionHints.append(RevisionHint(option: .rev, token: expected))
            return false
        }
    }
}
