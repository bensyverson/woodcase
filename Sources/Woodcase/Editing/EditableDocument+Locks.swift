//
//  EditableDocument+Locks.swift
//  Woodcase
//

import Foundation

public extension EditableDocument {
    /// The locked node that holds a node's lock: the node itself when it is locked, else
    /// the nearest locked node it is inside.
    ///
    /// A lock covers the locked node and everything inside it (Ben's ruling of
    /// 2026-10-28), so this is what an editor asks before it offers a write, and what the
    /// planner asks before it plans one (``EditPlanner/refuseLockedWrites(_:in:)``).
    ///
    /// ```swift
    /// document.lockingNodeID(of: "Ttl01")   // "Crd01": Title is inside the locked Card
    /// document.lockingNodeID(of: "Lse01")   // nil
    /// ```
    ///
    /// - Parameter nodeID: The node to ask about.
    /// - Returns: The id of the node to unlock, or `nil` when nothing locks it — and for
    ///   an id the document does not hold.
    func lockingNodeID(of nodeID: String) -> String? {
        var current: String? = nodeID
        while let id = current {
            if node(id: id)?.isLocked == true {
                return id
            }
            current = parentID(of: id)
        }
        return nil
    }

    /// The first locked node strictly inside a node, in tree order, or `nil` when there is
    /// none.
    ///
    /// - Parameter nodeID: The subtree root, which is not itself considered.
    /// - Returns: The id of the first locked descendant.
    internal func firstLockedDescendantID(of nodeID: String) -> String? {
        descendantIDs(of: nodeID).dropFirst().first { node(id: $0)?.isLocked == true }
    }
}
