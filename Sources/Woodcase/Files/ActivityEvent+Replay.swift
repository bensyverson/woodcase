//
//  ActivityEvent+Replay.swift
//  Woodcase
//

import Foundation

/// A logged inverse as `undo` applies it past a ``ActivityEvent/Kind/merge`` row.
///
/// On a document in the state a row recorded, its operations apply as they stand. Past a
/// merge row the document also holds the folded-in work, and two things the log recorded
/// no longer hold. An index no longer says where a node was. So each step that puts a
/// node or a page back lands beside the sibling it sat after, as a session's undo places
/// it (``Placement``); the sibling is read from the document without the folded-in work,
/// which is the one the row was written against.
///
/// And a kind is no longer the container's. The inverse of an insert or a move into a
/// container written without a `children` key ends in an `updateKind` that takes the
/// list away again. It means only that, but the operation has to carry a kind, and the
/// log records the container's as it was. A session's undo gives the step the
/// container's kind as it stands (``GuardedInverse/resolved(in:)``), and so does `undo`
/// of the log, so that what another writer has since written on the container is kept.
extension ActivityEvent {
    /// Whether an operation of ``inverse`` only takes back the child list an insert or
    /// a move gave a container.
    ///
    /// - Parameter operation: One operation of the inverse.
    /// - Returns: `true` for such a step.
    func isDeclarationStep(_ operation: EditOperation) -> Bool {
        guard case let .updateKind(update) = operation, update.emptyChildren == .absent else { return false }
        return forward.contains { forward in
            switch forward {
            case .insertNode, .moveNode: true
            default: false
            }
        }
    }

    /// The inverse as it is to be applied to a document holding folded-in work, tried in
    /// order on a copy.
    ///
    /// - Parameters:
    ///   - document: The document the inverse is about to be applied to. Not changed.
    ///   - unfolded: The document without the folded-in work, in the state this row
    ///     recorded. Not changed.
    /// - Returns: The operations, in order.
    /// - Throws: The ``EditingError`` of an operation the document no longer takes.
    func inverse(on document: EditableDocument, unfolded: EditableDocument) throws -> [EditOperation] {
        let target = EditableDocument(from: document.materialize())
        let recorded = EditableDocument(from: unfolded.materialize())
        return try inverse.map { operation in
            // The recorded document takes each step first, to show where it puts a node.
            try recorded.apply(operation)
            let step = GuardedInverse(operation: operation, keys: [], placement: recorded.placement(restoring: operation))
            let resolved = step.placement != nil || isDeclarationStep(operation) ? step.resolved(in: target) : operation
            try target.apply(resolved)
            return resolved
        }
    }
}
