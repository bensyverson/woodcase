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
        let list = childrenLists[listID] ?? RGAList<String>()
        let held = listID == Self.rootListID
            ? document.rootIDs(onPage: document.firstPageID)
            : document.children[listID] ?? []
        let siblings = held.filter { $0 != nodeID }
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
}
