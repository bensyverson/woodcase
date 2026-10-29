//
//  PenNode+Locked.swift
//  Woodcase
//

import Foundation

public extension PenNode {
    /// Whether the node is locked: its ``PenMetadata/WoodcaseKey/locked`` is the boolean
    /// `true`. Anything else — no key, `false`, or a value of another type — is unlocked.
    ///
    /// An editor neither hits nor selects a locked node on the canvas, nor anything inside
    /// it, but still lists it in its layers (Penumbra spec §14). The edit planner refuses
    /// every write to it and everything inside it but its ``LockExemptProperty`` values
    /// (``EditPlanner/refuseLockedWrites(_:in:)``); a node inside a locked one is covered
    /// though this reads `false` for it — ``EditableDocument/lockingNodeID(of:)`` answers
    /// that. Renderers and code generation ignore the lock, and Pen keeps the key on save.
    var isLocked: Bool {
        common.metadata?[woodcase: .locked] == .bool(true)
    }
}
