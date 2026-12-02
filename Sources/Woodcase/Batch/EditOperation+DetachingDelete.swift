//
//  EditOperation+DetachingDelete.swift
//  Woodcase
//

import Foundation

extension EditOperation {
    /// This operation, a delete of one node asked to detach rather than refuse.
    ///
    /// Run after the plan's own detaches, such a delete has nothing left to detach, and
    /// does not refuse for an instance written under a spelling Pen drops, which draws
    /// nothing and stays in the file as written.
    ///
    /// - Parameter nodeID: The deleted node.
    /// - Returns: The delete under ``DeleteNode/Instances/detach``; any other operation
    ///   unchanged.
    func detachingInstances(ofDelete nodeID: String) -> EditOperation {
        guard case var .deleteNode(delete) = self, delete.nodeID == nodeID else { return self }
        delete.instances = .detach
        return .deleteNode(delete)
    }
}
