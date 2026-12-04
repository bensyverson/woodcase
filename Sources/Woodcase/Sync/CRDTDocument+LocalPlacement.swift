//
//  CRDTDocument+LocalPlacement.swift
//  Woodcase
//

import Foundation

/// Where a local edit puts a node in its parent's list, so that the author's flat store
/// and every peer's read it at the same place.
///
/// A list's live entries are not the flat store's children. Concurrent moves leave
/// entries for nodes that settled elsewhere, a node being moved still holds its own, and
/// a node that fell to the root when its parent was deleted holds none there at all: it
/// reads after every node that does. So an index is resolved against the siblings the
/// flat store holds, never against the list's own count.
extension CRDTDocument {
    /// The list position a local insert, move or retype goes after to read at `index`
    /// among the siblings the flat store holds.
    ///
    /// A sibling before that index with no entry in the list is given one first, at the
    /// place it reads, since nothing can be inserted after a node the list does not hold.
    ///
    /// - Parameters:
    ///   - index: The index among the other siblings, or `nil` to append.
    ///   - listID: The parent's list.
    ///   - nodeID: The node being placed, which is not one of its own siblings.
    ///   - document: The flat store, before the edit.
    /// - Returns: The position to insert after, `nil` for the head of the list; and the
    ///   operations that gave siblings their entries, to send ahead of the insert.
    func placement(
        at index: Int?, in listID: String, placing nodeID: String, document: EditableDocument
    ) -> (after: PositionID?, operations: [CRDTOperation]) {
        placement(at: index, in: listID, among: document.replicatedList(listID).filter { $0 != nodeID })
    }

    /// ``placement(at:in:placing:document:)`` among siblings the caller names, such as
    /// the pages of ``rootListID``.
    ///
    /// - Parameters:
    ///   - index: The index among the siblings, or `nil` to append.
    ///   - listID: The list.
    ///   - siblings: The ids the list reads as holding, the placed one left out.
    /// - Returns: The position to insert after, and the operations that gave siblings
    ///   their entries.
    func placement(
        at index: Int?, in listID: String, among siblings: [String]
    ) -> (after: PositionID?, operations: [CRDTOperation]) {
        let list = childrenLists[listID] ?? RGAList<String>()
        let preceding = siblings.prefix(index ?? siblings.count)
        let listed = Set(list.elements)

        var after: PositionID? = if index == nil {
            list.positionID(atIndex: list.count - 1)
        } else {
            preceding.last(where: listed.contains).flatMap { findPositionID(for: $0, in: list) }
        }
        var operations: [CRDTOperation] = []
        for sibling in preceding where !listed.contains(sibling) {
            let timestamp = nextPositionTimestamp()
            childrenLists[listID, default: RGAList<String>()].insert(sibling, after: after, timestamp: timestamp)
            operations.append(makeOp(.listInsert(CRDTOperation.ListInsert(
                listID: listID, elementID: sibling, afterPositionID: after, positionTimestamp: timestamp
            ))))
            after = PositionID(timestamp: timestamp)
        }
        return (after, operations)
    }

    /// Inserts an entry into a list, here and on every peer.
    ///
    /// - Parameters:
    ///   - elementID: The node or page the entry names.
    ///   - listID: The list.
    ///   - after: The position to insert after, or `nil` for the head.
    /// - Returns: The operation to replicate.
    func insertingEntry(for elementID: String, in listID: String, after: PositionID?) -> CRDTOperation {
        let timestamp = nextPositionTimestamp()
        childrenLists[listID, default: RGAList<String>()].insert(elementID, after: after, timestamp: timestamp)
        return makeOp(.listInsert(CRDTOperation.ListInsert(
            listID: listID, elementID: elementID, afterPositionID: after, positionTimestamp: timestamp
        )))
    }

    /// Deletes every live entry an id holds, in any list.
    ///
    /// - Parameter elementID: The node or page.
    /// - Returns: The operations to replicate.
    func deletingEntries(for elementID: String) -> [CRDTOperation] {
        findAllEntries(for: elementID)
            .sorted { ($0.listID, $0.positionID) < ($1.listID, $1.positionID) }
            .map { entry in
                childrenLists[entry.listID]?.delete(positionID: entry.positionID)
                return makeOp(.listDelete(CRDTOperation.ListDelete(listID: entry.listID, positionID: entry.positionID)))
            }
    }

    /// Moves an id's entry into a list, deleting every other entry it holds: concurrent
    /// moves leave several, and one left behind could place the id ahead of where this
    /// move puts it.
    ///
    /// - Parameters:
    ///   - elementID: The node or page.
    ///   - oldListID: The list it reads in now, whose entry is the one that moves.
    ///   - newListID: The list it moves into.
    ///   - after: The position to land after, from ``placement(at:in:among:)``.
    /// - Returns: The operations to replicate.
    func movingEntry(
        for elementID: String, from oldListID: String, to newListID: String, after: PositionID?
    ) -> [CRDTOperation] {
        var entries = findAllEntries(for: elementID).sorted {
            ($0.listID != oldListID ? 1 : 0, $0.listID, $0.positionID) < ($1.listID != oldListID ? 1 : 0, $1.listID, $1.positionID)
        }
        guard !entries.isEmpty else { return [insertingEntry(for: elementID, in: newListID, after: after)] }
        let source = entries.removeFirst()
        childrenLists[source.listID]?.delete(positionID: source.positionID)
        let timestamp = nextPositionTimestamp()
        // One atomic move: tombstone the source, insert into the target.
        var ops = [makeOp(.listMove(CRDTOperation.ListMove(
            sourceListID: source.listID,
            targetListID: newListID,
            positionID: source.positionID,
            afterPositionID: after,
            newPositionTimestamp: timestamp
        )))]
        childrenLists[newListID, default: RGAList<String>()].insert(elementID, after: after, timestamp: timestamp)
        for entry in entries {
            childrenLists[entry.listID]?.delete(positionID: entry.positionID)
            ops.append(makeOp(.listDelete(CRDTOperation.ListDelete(listID: entry.listID, positionID: entry.positionID))))
        }
        return ops
    }
}
