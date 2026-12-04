//
//  PendingPlacements.swift
//  Woodcase
//

import Foundation

/// Where the earlier edits of a list have put the nodes they move or insert, laid over
/// the document those edits have not been applied to.
///
/// The lock rule judges every edit against the document as it stands, which answers
/// wrongly for a removal: a node an earlier edit moved out of a subtree is no longer
/// removed with it, and one moved in now is.
struct PendingPlacements: Friendly {
    /// Where one node was put.
    struct Place: Friendly {
        /// Its new parent, or `nil` at the top level.
        var parentID: String?

        /// The page a top-level place names; `nil` to stay on the node's own.
        var pageID: String?
    }

    /// Node id → where it was last put.
    private(set) var places: [String: Place] = [:]

    /// Records what an edit moves or inserts.
    mutating func record(_ operation: EditOperation) {
        switch operation {
        case let .moveNode(move):
            places[move.nodeID] = Place(parentID: move.newParentID, pageID: move.pageID)
        case let .insertNode(insert):
            places[insert.node.id] = Place(parentID: insert.parentID, pageID: insert.pageID)
        default:
            break
        }
    }

    /// A node and everything under it once the edits so far have run.
    ///
    /// - Parameters:
    ///   - id: The subtree's root.
    ///   - document: The document the edits have not been applied to.
    /// - Returns: The ids, the root first.
    func subtree(of id: String, in document: EditableDocument) -> [String] {
        let arrivals = Dictionary(grouping: places.keys.sorted()) { places[$0]?.parentID ?? "" }
        var result: [String] = []
        var seen: Set<String> = []
        var pending = [id]
        while let next = pending.popLast() {
            guard seen.insert(next).inserted else { continue }
            result.append(next)
            let stayed = document.componentChildIDs(of: next).filter { child in
                places[child].map { $0.parentID == next } ?? true
            }
            pending += (stayed + (arrivals[next] ?? [])).reversed()
        }
        return result
    }

    /// The nodes the edits put at the top level of a page by naming it.
    func arrivals(onPage pageID: String) -> [String] {
        places.keys.filter { places[$0]?.parentID == nil && places[$0]?.pageID == pageID }.sorted()
    }
}
