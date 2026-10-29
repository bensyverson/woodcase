//
//  LockedWrite.swift
//  Woodcase
//

import Foundation

/// A planned write the lock refuses: the node it writes, the locked node that refuses it,
/// and how the two are related.
///
/// A locked node (``PenNode/isLocked``) refuses every planned write to itself and to
/// everything inside it, and any removal of it, except a write that changes only its
/// ``LockExemptProperty`` values — the lock, the default text style mark, visibility, the name
/// (Ben's rulings of 2026-10-28 and 2026-10-29). ``EditPlanner/refuseLockedWrites(_:in:)`` finds the first such write;
/// ``BatchError/nodeLocked(_:)`` carries it, and ``EditRefusal/Detail/nodeLocked(nodeID:lockedNodeID:relation:)``
/// hands its ids to an editor.
///
/// ```swift
/// // Board/Card is locked; a set aimed at its child Title is refused.
/// write.nodeID        // "Ttl01"
/// write.lockedNodeID  // "Crd01"
/// write.relation      // .insideLocked
/// ```
public struct LockedWrite: Friendly {
    /// How the written node stands to the locked node that refuses the write.
    public enum Relation: String, Friendly, CaseIterable {
        /// The written node is itself locked.
        case isLocked
        /// The written node is inside a locked node.
        case insideLocked
        /// The written node holds a locked node that the edit would remove: a delete or a
        /// replace of something a locked node is inside.
        case holdsLocked
    }

    /// Creates the record of a refused write.
    ///
    /// - Parameters:
    ///   - nodeID: The node the write changes, removes or adds into.
    ///   - path: That node's name path, for a message.
    ///   - lockedNodeID: The locked node that refuses it — the one to unlock.
    ///   - lockedPath: That node's name path, which the remedy unlocks.
    ///   - relation: How the two stand to each other.
    public init(nodeID: String, path: String, lockedNodeID: String, lockedPath: String, relation: Relation) {
        self.nodeID = nodeID
        self.path = path
        self.lockedNodeID = lockedNodeID
        self.lockedPath = lockedPath
        self.relation = relation
    }

    /// The node the write changes, removes or adds into.
    public var nodeID: String

    /// The written node's name path.
    public var path: String

    /// The locked node that refuses the write: the node itself, the nearest locked node it
    /// is inside, or a locked node inside it that the edit would remove.
    public var lockedNodeID: String

    /// The locked node's name path, which the remedy's unlock names.
    public var lockedPath: String

    /// How the written node stands to the locked one.
    public var relation: Relation
}
