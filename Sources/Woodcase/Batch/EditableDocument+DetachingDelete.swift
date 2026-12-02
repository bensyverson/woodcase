//
//  EditableDocument+DetachingDelete.swift
//  Woodcase
//

import Foundation

extension EditableDocument {
    /// Whether detaching a node's own instances leaves no drawn instance of another
    /// component the delete removes: one the node holds, whose instances `rm --detach`
    /// does not detach, so the delete must go on refusing for them.
    ///
    /// - Parameters:
    ///   - nodeID: The node being deleted.
    ///   - removed: It and its descendants.
    func detachingStrandsNothingElse(than nodeID: String, removing removed: Set<String>) -> Bool {
        let held = removed.filter { $0 != nodeID && componentRegistry[$0] != nil }
        return held.allSatisfy { instanceIDs(ofComponent: $0).allSatisfy(removed.contains) }
            && appliedInstanceIDsInFills(of: held, outside: removed).isEmpty
    }
}
