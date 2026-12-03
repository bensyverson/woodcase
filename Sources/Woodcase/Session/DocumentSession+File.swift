//
//  DocumentSession+File.swift
//  Woodcase
//

import Foundation

extension DocumentSession {
    /// Folds the document the file now holds into the live one.
    ///
    /// The session's ``merger`` diffs three ways — the base is the document as the file
    /// was last known to hold it, ours the live document, theirs the file's — and
    /// returns operations that take every external change while keeping every unwritten
    /// local one; where both changed the same key, the local value wins and the conflict
    /// is reported (ruling 3 in the session design). The operations then go through the
    /// same path as a local edit — normalized, keyed, given guarded inverses, through
    /// the CRDT in collaborative mode, so collaborators who cannot see the file receive
    /// them — but under the file's writer:
    ///
    /// - the ledger stamps every key the merge wrote with the writer, so the local
    ///   author's undo keeps it;
    /// - nothing joins the undo history, and redo and the open undo group are left alone;
    /// - no activity is written — whoever wrote the file logged it;
    /// - the file's document becomes the merge base, and the session is in sync with its
    ///   file unless local work survived the merge (``MergeResult/keepsLocalChanges``).
    ///
    /// Like a local edit, the merge lands whole or not at all: if an operation fails,
    /// the ones before it are taken back, the base does not move, and the error is
    /// rethrown.
    ///
    /// Documents of several pages are not merged yet. When the file changed and any side
    /// has more than one page, a session with nothing unsynced and no collaborators
    /// takes the file's document whole: the invalidation is full, and the undo and redo
    /// stacks are cleared (``CommittedChange/UndoEffect/clearedHistory``). Otherwise,
    /// and for any change of page in a collaborative session, nothing is applied, the
    /// base does not move and the change reports
    /// ``MergeConflict/Kind/pagesNotMerged``, so no later save writes over the file.
    ///
    /// - Parameters:
    ///   - written: The document the file holds now.
    ///   - writer: Who wrote it, when the activity log says; `nil` credits
    ///     ``Author/external``.
    /// - Returns: The committed change, its ``CommittedChange/conflicts`` copied from the
    ///   merge. With nothing to apply, a change that keeps the current sequence.
    /// - Throws: ``SessionError/mergeUnavailable`` for a session without a merger,
    ///   ``SessionError/fileStateUnknown`` for one that never knew its file's contents,
    ///   or the ``EditingError`` of the operation that failed.
    func commitFile(_ written: PenDocument, author writer: Author?) throws -> CommittedChange {
        guard let merger else { throw SessionError.mergeUnavailable }
        guard let base else { throw SessionError.fileStateUnknown }
        let writer = writer ?? .external
        let theirs = EditableDocument(from: written)
        let severalPages = [base, document, theirs].contains { $0.pages.count > 1 }
        if severalPages, base.materialize() != theirs.materialize() {
            guard document.crdtDocument == nil, !hasUnsyncedChanges else {
                return refusedFile(by: writer)
            }
            return replaceDocument(with: written, adopting: theirs, by: writer)
        }
        // A file that did not change on several pages leaves nothing to merge.
        let result = severalPages ? MergeResult(keepsLocalChanges: hasUnsyncedChanges)
            : merger.merge(base: base, ours: document, theirs: theirs)
        if result.conflicts.contains(where: { $0.kind == .pagesNotMerged })
            || (document.crdtDocument != nil && result.operations.contains { $0.subjectPageID != nil })
        {
            return refusedFile(by: writer)
        }

        let change: CommittedChange
        if result.operations.isEmpty {
            var empty = emptyChange(origin: .file)
            empty.author = writer
            empty.conflicts = result.conflicts
            change = empty
        } else {
            change = try applyMerge(result, by: writer)
        }

        mergeBase = .built(theirs)
        if result.keepsLocalChanges {
            fileDiffersFromDocument = true
        } else {
            syncedSequence = sequence
            fileDiffersFromDocument = false
        }
        return change
    }

    /// The change for a file that cannot be followed: nothing applied, the base kept so
    /// a save still finds the file changed, and the session marked as differing from it.
    private func refusedFile(by writer: Author) -> CommittedChange {
        fileDiffersFromDocument = true
        var change = emptyChange(origin: .file)
        change.author = writer
        change.conflicts = MergeResult.pagesNotMerged.conflicts
        return change
    }

    /// Takes the file's document whole, as a session with nothing to lose may.
    private func replaceDocument(
        with written: PenDocument, adopting theirs: EditableDocument, by writer: Author
    ) -> CommittedChange {
        let before = document.pages
        let ids = Set(document.nodes.keys).union(theirs.nodes.keys)
        document.replaceContents(with: written)
        sequence += 1
        syncedSequence = sequence
        fileDiffersFromDocument = false
        mergeBase = .built(theirs)
        history = UndoHistory()
        ledger = ChangeLedger()
        var invalidation = ChangeInvalidation(nodes: ids, category: .structural, structural: true, full: true)
        invalidation.documentLevel = DocumentChangeKey.pageDifferences(from: before, to: document.pages)
        return CommittedChange(
            origin: .file,
            author: writer,
            applied: [],
            invalidation: invalidation,
            sequence: sequence,
            documentRevision: document.documentRevision,
            isUndoable: false,
            isDirtying: false,
            undoEffect: .clearedHistory
        )
    }

    /// Applies a merge's operations under the file's writer, all of them or none.
    ///
    /// - Parameters:
    ///   - result: The merge.
    ///   - writer: Who wrote the file.
    /// - Returns: The committed change.
    /// - Throws: The ``EditingError`` of the operation that failed, after taking back the
    ///   operations before it.
    private func applyMerge(_ result: MergeResult, by writer: Author) throws -> CommittedChange {
        let crdtBefore = result.operations.count > 1 ? document.crdtDocument?.snapshot() : nil
        var pending = PendingChange(logsActivity: false)
        do {
            // The merge checked its result whole for component loops; its steps may pass
            // through one between two of them (theirs swapped which component holds which).
            try document.allowingComponentLoops {
                for operation in result.operations {
                    try apply(operation, into: &pending)
                }
            }
        } catch {
            abandon(pending, restoring: crdtBefore)
            throw error
        }
        return commit(
            pending,
            origin: .file,
            isUndoable: false,
            by: writer,
            isDirtying: result.keepsLocalChanges,
            conflicts: result.conflicts
        )
    }
}
