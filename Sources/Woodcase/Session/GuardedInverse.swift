//
//  GuardedInverse.swift
//  Woodcase
//

import Foundation

/// One step of an undo, with the keys that guard it and the place it restores.
///
/// A document session applies an undo step only when no other author has written its
/// ``keys`` since the edit it undoes. Steps are as small as the keys: an override or
/// property write splits into one step per key, so a step another author contested
/// can be dropped without touching its neighbors.
///
/// A step that puts a node back — the move back of a move, the re-insert of a delete —
/// carries a ``placement``. Its index is decided when the step is applied
/// (``resolved(in:)``), anchored on a sibling, so a sibling someone else inserted in
/// the meantime does not knock the node out of place. The operation itself is an
/// ordinary ``EditOperation`` and needs no new case or wire format.
public struct GuardedInverse: Friendly {
    /// Creates a step.
    ///
    /// - Parameters:
    ///   - operation: The operation that undoes the edit.
    ///   - keys: The keys the undone edit wrote, which guard this step.
    ///   - placement: Where a restored node lands, for a move or an insert.
    public init(operation: EditOperation, keys: [ChangeKey], placement: Placement? = nil) {
        self.operation = operation
        self.keys = keys
        self.placement = placement
    }

    /// The operation that undoes the edit, with its captured index as the fallback.
    public var operation: EditOperation

    /// The keys the undone edit wrote, which guard this step.
    public var keys: [ChangeKey]

    /// Where a restored node or page lands, for a move or an insert; `nil` otherwise.
    public var placement: Placement?

    /// The operation to apply now, its index re-derived from ``placement``.
    ///
    /// A move or an insert takes its parent and index from the placement, resolved
    /// against the document as it stands. A step that restores one metadata entry
    /// writes that entry back onto the node's metadata as it stands, keeping every
    /// other entry. Every other operation is returned unchanged.
    ///
    /// - Parameter document: The document the step is about to be applied to.
    /// - Returns: The operation to apply.
    public func resolved(in document: EditableDocument) -> EditOperation {
        guard let placement else {
            return resolvedPageField(in: document) ?? resolvedDeclaration(in: document)
                ?? resolvedMetadataEntry(in: document) ?? operation
        }
        switch operation {
        case var .moveNode(move):
            move.newParentID = placement.parentID
            move.pageID = placement.pageID
            move.index = placement.index(placing: move.nodeID, in: document)
            return .moveNode(move)
        case var .insertNode(insert):
            insert.parentID = placement.parentID
            insert.pageID = placement.pageID
            insert.index = placement.index(placing: insert.node.id, in: document)
            return .insertNode(insert)
        case var .movePage(move):
            move.index = placement.pageIndex(placing: move.pageID, in: document) ?? max(document.pages.count - 1, 0)
            return .movePage(move)
        case var .insertPage(insert):
            insert.index = placement.pageIndex(placing: insert.page.id, in: document)
            return .insertPage(insert)
        default:
            return operation
        }
    }

    /// Whether the step only takes back a container's child list and the container is
    /// gone, which leaves it nothing to do.
    ///
    /// Such a step has no key to be weighed by, so applying it would fail the whole
    /// undo, every time it was tried.
    ///
    /// - Parameter document: The document the step is about to be applied to.
    /// - Returns: `true` when the step is to be passed over.
    func isMoot(in document: EditableDocument) -> Bool {
        guard case let .updateKind(update) = operation, keys.isEmpty else { return false }
        return document.nodes[update.nodeID] == nil
    }

    /// A step with no keys that writes only whether a container declares its child
    /// list, carrying the kind the container has now.
    private func resolvedDeclaration(in document: EditableDocument) -> EditOperation? {
        guard case var .updateKind(update) = operation, keys.isEmpty,
              let node = document.nodes[update.nodeID]
        else { return nil }
        update.kind = node.kind
        return .updateKind(update)
    }

    /// A step that restores one field of a page's header, the other field kept as the
    /// page stands, so another author's write to it survives.
    private func resolvedPageField(in document: EditableDocument) -> EditOperation? {
        guard case var .updatePage(update) = operation, keys.count == 1,
              case let .page(_, field) = keys[0], let page = document.page(id: update.pageID)
        else { return nil }
        if field != .name {
            update.name = page.name
        }
        if field != .extras {
            update.extras = page.extras
        }
        return .updatePage(update)
    }
}
