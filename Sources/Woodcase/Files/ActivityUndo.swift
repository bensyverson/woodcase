//
//  ActivityUndo.swift
//  Woodcase
//

import Foundation

/// Reverses the tail of the activity log against the document it describes.
///
/// This is `woodcase undo`, minus the argv and the sentences: the walk back through the
/// log, the revision checks that make each inverse exact, and the replay through an
/// ``ActivityRecorder`` so the reversal is itself recorded. A library caller with a log
/// and a transaction can undo an edit without going through the CLI:
///
/// ```swift
/// try await PenFileTransaction.run(at: url, identity: "ana") { document, recorder in
///     try ActivityUndo.reverse(in: document, through: recorder, editing: url, identity: "ana")
/// }
/// ```
///
/// ## Read under the lock
///
/// The log is read *inside* the transaction's body, so it is read under the same lock
/// that guards the .pen file: no other writer can commit an edit between the read and
/// the revision check.
///
/// ## What a step is
///
/// By default a step is one whole transaction — every event sharing one batch id,
/// reversed in the opposite order to the one it was applied in — because that is what
/// the reader ran. ``UndoUnit/event`` reverses one row of the log instead. See
/// ``UndoUnit``.
///
/// The walk is one event at a time either way; what a transaction changes is only
/// whether the next event *counts* against `limit`. That is what makes the two units
/// compose: after an ``UndoUnit/event`` undo has taken the last row of a command, a
/// plain undo finishes the rest of that command as one step, because each remaining row
/// is judged on its own revision and they share a batch id. Grouping the rows up front
/// instead would have judged the command by a row that was already reversed, and
/// answered "nothing to undo" to a reader who could see five rows left.
///
/// ## Where it stops
///
/// The walk stops at the first step it cannot reverse and says which one, rather than
/// throwing: a run that reversed two steps and then met somebody else's edit keeps the
/// two — discarding good work to report a refusal helps nobody — and the caller decides
/// how loudly to say why. A run that reversed *nothing* returns an empty ``Result``
/// with the same ``Result/stopped`` step, and the caller's transaction, having changed
/// nothing, writes nothing.
public enum ActivityUndo {
    /// What one reversal produced.
    public struct Result: Friendly {
        /// Describes a finished reversal.
        ///
        /// - Parameters:
        ///   - undone: The events reversed, newest first.
        ///   - stopped: The step that ended the walk early, or `nil` if none did.
        ///   - recorded: How many events the log holds for this file.
        ///   - migration: The `migrate` row directly above an external row that stopped
        ///     the walk, if one is.
        public init(undone: [ActivityEvent], stopped: UndoStep?, recorded: Int, migration: ActivityEvent? = nil) {
            self.undone = undone
            self.stopped = stopped
            self.recorded = recorded
            self.migration = migration
        }

        /// The events whose inverses were replayed, in the order they were reversed —
        /// newest first, so the list reads as the history running backwards.
        public var undone: [ActivityEvent]

        /// The step the walk refused to go past, or `nil` when it stopped because it
        /// had reversed everything it was asked for, or run out of log.
        ///
        /// Always one of ``UndoStep/blockedByOther(_:)``, ``UndoStep/blockedByStale(_:)``
        /// or ``UndoStep/blockedByExternal(_:)``.
        public var stopped: UndoStep?

        /// How many events the log holds for this file, so a caller reporting "nothing
        /// to undo" can tell an unlogged file from one whose history is all undone.
        public var recorded: Int

        /// The ``ActivityEvent/Kind/migrate`` row logged directly after the
        /// ``ActivityEvent/Kind/external`` row that stopped the walk, or `nil` when the
        /// walk stopped for anything else.
        ///
        /// A migrate records an external row first when the log does not explain the
        /// file it found. That is what history written by a build of an older .pen
        /// format looks like: its rows name revisions of a document this build never
        /// holds, so they cannot be replayed. An edit made outside woodcase just before
        /// the migrate looks the same.
        public var migration: ActivityEvent?
    }

    /// Walks the log's tail for one file, newest-first, replaying inverses.
    ///
    /// - Parameters:
    ///   - document: The document the transaction opened.
    ///   - recorder: The recorder every inverse is applied through, so each one is
    ///     logged as an ``ActivityEvent/Kind/undo`` event. Events it has *already*
    ///     recorded — the ``ActivityEvent/Kind/external`` row a transaction records when
    ///     it finds the file changed behind the log's back — count as the newest part of
    ///     the tail, which is what makes an undo refuse to step past an outside edit it
    ///     is the first to notice.
    ///   - url: The .pen file being undone.
    ///   - log: The log to read. `nil` resolves the file's own through
    ///     ``ActivityLogLocation``, which is what every verb wants.
    ///   - identity: The name running the undo. Its own events are the candidates.
    ///   - allIdentities: Whether every identity's events are candidates.
    ///   - limit: How many steps to reverse at most.
    ///   - unit: What one step is. See ``UndoUnit``.
    /// - Returns: What was reversed, and what stopped the walk.
    /// - Throws: ``PenFileError`` if the log cannot be read, and anything
    ///   ``ActivityRecorder/apply(_:expecting:as:)`` throws while replaying an inverse.
    @discardableResult
    public static func reverse(
        in document: EditableDocument,
        through recorder: ActivityRecorder,
        editing url: URL,
        log: ActivityLog? = nil,
        identity: String,
        allIdentities: Bool = false,
        limit: Int = 1,
        unit: UndoUnit = .transaction
    ) throws -> Result {
        let recorded = try ActivityReader(log: log ?? ActivityLogLocation.log(for: url))
            .read(file: url).events
        let events = recorded + recorder.events

        var undone: [ActivityEvent] = []
        var stopped: UndoStep?
        var migration: ActivityEvent?
        var steps = 0
        var afterUndo = false
        // The batch id of the event just reversed, or nil when the last thing the walk
        // did was anything else. An event carrying the same id belongs to the same
        // command and rides along inside the step already counted.
        var continuing: String?
        var index = events.count - 1
        // Past a merge row: the document without the work it folded in, and the nodes
        // that work touched. See ``unfold(_:from:)``.
        var unfolding: Unfolding?
        // The rows earlier calls reversed, and their undos, which a merge row below
        // them has to be reached back through.
        var passed = PassedRows()

        walk: while index >= 0 {
            let event = events[index]
            let continues = unit == .transaction && continuing != nil && event.batch == continuing
            guard continues || steps < limit else { break }
            index -= 1
            // Reversed before the merge row could be unfolded: the unfolded document
            // steps back over it too, and it is not offered again.
            if passed.takeReversed(event) {
                unfolding?.replay(event.inverse)
                continuing = nil
                continue
            }
            let decision = UndoStep.decide(
                event,
                currentRevision: document.documentRevision,
                identity: identity,
                allIdentities: allIdentities,
                afterUndo: afterUndo,
                unfolded: unfolding.map { $0.judging(event, in: document) }
            )
            switch decision {
            case .undo:
                // One local edit per event, labeled undo: the event's inverse lands
                // whole or not at all, through the same session as any other write.
                // A row the document itself explains replays exactly; one only the
                // unfolded document explains is fitted to the folded-in work.
                if let unfolding, !LogLineage.explains(event, at: document.documentRevision) {
                    // A state nobody has held, so an author's guards stand.
                    try recorder.apply(event.inverse(on: document, unfolded: unfolding.document), as: .undo)
                } else {
                    // Back to a state the file held, as a session's undo goes.
                    _ = try document.replayingSettledState {
                        try recorder.apply(event.inverse, as: .undo)
                    }
                }
                unfolding?.replay(event.inverse)
                undone.append(event)
                if !continues {
                    steps += 1
                }
                // An external row is nobody's command, so nothing rides along with it.
                continuing = event.op == .external ? nil : event.batch
            case .stepOverUndo:
                passed.pass(event)
                afterUndo = true
                continuing = nil
            case .stepOverUndone:
                passed.pass(event)
                continuing = nil
            case .stepOverRewrite:
                // Does not end a command's run of events either: a migrate is between
                // two commands, never inside one, so the batch id decides as before.
                break
            case .stepOverMerge:
                // Not a command either: the batch id decides as before.
                var unfolded = Self.unfold(event, from: unfolding?.document ?? document)
                // Earlier undos have moved the file off the revision the row recorded.
                if unfolded == nil, unfolding == nil, let rewound = passed.rewinding(document) {
                    unfolded = Self.unfold(event, from: rewound)
                    if unfolded != nil {
                        passed.reachBelow()
                    }
                }
                unfolding = unfolded.map { $0.adding(unfolding?.folded ?? []) }
            case .reachedCreation:
                break walk
            case .blockedByOther, .blockedByStale:
                stopped = decision
                break walk
            case .blockedByExternal:
                stopped = decision
                // `index` has already stepped below this event, so the row logged
                // after it is two above.
                migration = events.dropFirst(index + 2).first.flatMap { $0.op == .migrate ? $0 : nil }
                break walk
            }
        }
        return Result(undone: undone, stopped: stopped, recorded: recorded.count, migration: migration)
    }

    /// The document as it would be without a merge row's folded-in work, so the rows
    /// below it can still be judged exactly.
    ///
    /// A ``ActivityEvent/Kind/merge`` row's inverse takes the folded-in work back out of
    /// the state the row recorded. When the document — or the unfolded document of a
    /// merge row above — is in that state, replaying the inverse on a copy gives the
    /// state the session's own rows were written against, and their revisions chain
    /// again. Otherwise — a row with no inverse (the work came from a collaborator), or a
    /// state something has moved on from — there is nothing exact to judge by, and the
    /// rows below are judged against the document as usual.
    ///
    /// - Parameters:
    ///   - row: The merge row.
    ///   - document: The document, or the unfolded document of a merge row above.
    /// - Returns: The unfolded document and the nodes the folded-in work touched, or
    ///   `nil` when it cannot be built exactly.
    private static func unfold(_ row: ActivityEvent, from document: EditableDocument) -> Unfolding? {
        guard !row.inverse.isEmpty, LogLineage.explains(row, at: document.documentRevision) else { return nil }
        let unfolded = EditableDocument(from: document.materialize())
        do {
            // Back to a state the session held, so no guard on authored writes refuses
            // it: another writer may have repaired what an author could not write.
            try unfolded.replayingSettledState {
                for operation in row.inverse {
                    try unfolded.apply(operation)
                }
            }
        } catch {
            return nil
        }
        return Unfolding(document: unfolded, folded: Set(row.nodes))
    }

    /// The walk's view past one or more merge rows.
    ///
    /// Not `Friendly`: it holds an ``EditableDocument``, a reference type that is
    /// neither `Codable` nor `Sendable`, and it never leaves the walk.
    private struct Unfolding {
        /// The document without the folded-in work.
        let document: EditableDocument

        /// Every node the folded-in work touched.
        let folded: Set<String>

        /// The same view, also counting the nodes of merge rows above it.
        func adding(_ nodes: Set<String>) -> Unfolding {
            Unfolding(document: document, folded: folded.union(nodes))
        }

        /// Replays an undone row's inverse on the unfolded document too, so the next
        /// row down is judged against the state before it.
        func replay(_ inverse: [EditOperation]) {
            document.replayingSettledState {
                for operation in inverse {
                    try? document.apply(operation)
                }
            }
        }

        /// What ``UndoStep/decide(_:currentRevision:identity:allIdentities:afterUndo:unfolded:)``
        /// is told about an event below the merge rows.
        ///
        /// An event this view explains has its inverse run on the real document, which
        /// the folded-in work has changed in ways ``touches(_:in:)`` does not see: an old
        /// parent deleted or retyped, a lock put around the node. So the inverse is
        /// tried on a copy first, as it will be applied
        /// (``ActivityEvent/inverse(on:unfolded:)``), and one that is refused counts as
        /// reaching that work.
        func judging(_ event: ActivityEvent, in current: EditableDocument) -> UndoStep.Unfolded {
            let revision = document.documentRevision
            return UndoStep.Unfolded(
                revision: revision,
                touchesFoldedWork: touches(event, in: current)
                    || LogLineage.explains(event, at: revision) && !takes(event, on: current)
            )
        }

        /// Whether the real document takes an event's inverse: every operation applies,
        /// and none writes what the folded-in work has locked.
        private func takes(_ event: ActivityEvent, on current: EditableDocument) -> Bool {
            guard let inverse = try? event.inverse(on: current, unfolded: document) else { return false }
            return (try? EditPlanner.refuseLockedWrites(inverse, in: current)) != nil
        }

        /// Whether undoing an event would reach folded-in work: its subject, or what an
        /// operation of its inverse removes or rebuilds, is a node the work touched or
        /// holds one in the document, or the inverse writes a node the work touched.
        ///
        /// The inverse is weighed as well as the subject because it can write more than
        /// the row names. The step that takes back a container's child list writes
        /// nothing another writer could have written, since it keeps the kind the
        /// container has (``ActivityEvent/inverse(on:unfolded:)``).
        func touches(_ event: ActivityEvent, in document: EditableDocument) -> Bool {
            guard let subject = event.nodes.first else { return false }
            let writes = event.inverse.filter { !event.isDeclarationStep($0) }
            return holdsFoldedWork(subject, in: document) || writes.contains { operation in
                switch operation {
                case let .deleteNode(op):
                    holdsFoldedWork(op.nodeID, in: document)
                case let .replaceSubtree(op):
                    holdsFoldedWork(op.node.id, in: document)
                case let .detachRef(op):
                    holdsFoldedWork(op.refNodeID, in: document)
                case let .deletePage(op):
                    holdsFoldedWork(op.pageID, in: document)
                // A parent that only gains or loses an entry in its list is not written.
                case let .insertNode(op):
                    folded.contains(op.node.id)
                case let .moveNode(op):
                    folded.contains(op.nodeID)
                default:
                    ActivityEvent.nodeIDs(touchedBy: operation).contains(where: folded.contains)
                }
            }
        }

        /// Whether a node or page is, or holds, one the folded-in work touched.
        private func holdsFoldedWork(_ subject: String, in document: EditableDocument) -> Bool {
            folded.contains { node in
                node == subject || document.ancestors(of: node).contains(subject)
                    || document.pageID(containing: node) == subject
            }
        }
    }
}
