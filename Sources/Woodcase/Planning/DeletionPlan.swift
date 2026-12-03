//
//  DeletionPlan.swift
//  Woodcase
//

import Foundation

/// What ``EditPlanner/planDelete(nodeIDs:in:)`` decided a delete becomes: the edits, the
/// nodes they delete, and the connectors that go with those nodes.
///
/// Submit ``operations`` as one edit, so one undo brings the nodes and their connectors
/// back together.
///
/// ```swift
/// let plan = try EditPlanner.planDelete(nodeIDs: ["Card"], in: document)
/// plan.connectorIDs   // ["K1", "K3"], attached to Card or to something inside it
/// try session.submit(.local(LocalEdit(operations: plan.operations)))
/// ```
public struct DeletionPlan: Friendly {
    /// Creates a plan.
    ///
    /// - Parameters:
    ///   - operations: The deletes, connectors first.
    ///   - nodeIDs: The nodes asked for, each once, none inside another.
    ///   - connectorIDs: The connectors deleted because an end was.
    ///   - movedComponentIDs: The components moved out of the way of the delete.
    ///   - detachedInstanceIDs: The instances the delete turns into copies.
    ///   - placed: The moved components given a new place, as they will be.
    ///   - splitConnectorIDs: The connectors a move leaves joining two pages.
    public init(
        operations: [EditOperation], nodeIDs: [String], connectorIDs: [String],
        movedComponentIDs: [String] = [], detachedInstanceIDs: [String] = [],
        placed: [PenNode] = [], splitConnectorIDs: [String] = []
    ) {
        self.operations = operations
        self.nodeIDs = nodeIDs
        self.connectorIDs = connectorIDs
        self.movedComponentIDs = movedComponentIDs
        self.detachedInstanceIDs = detachedInstanceIDs
        self.placed = placed
        self.splitConnectorIDs = splitConnectorIDs
    }

    /// The edits, in order: any moves of components out of the way, then each connector
    /// taken along, then each delete asked for.
    ///
    /// Connectors go first so that the undo, which runs the reverse, puts the nodes back
    /// before the connectors that name them.
    public var operations: [EditOperation]

    /// The nodes asked for, as stored ids in the order given, each once and none inside
    /// another — a node inside one already deleted goes with it. Empty for a page delete.
    public var nodeIDs: [String]

    /// The connectors deleted because an end was attached to a deleted node or to
    /// anything inside one, in document order. A connector among ``nodeIDs``, or inside
    /// one of them, is not listed: it is already deleted.
    public var connectorIDs: [String]

    /// Under ``ComponentDisposition/move``, the components moved to the first page left,
    /// so the delete does not remove them.
    public var movedComponentIDs: [String]

    /// Under ``ComponentDisposition/detach``, the instances elsewhere the delete turns into
    /// copies: stored ids, and the addresses of those slot fills write.
    public var detachedInstanceIDs: [String]

    /// The moved components given a new place, each as it will be.
    public var placed: [PenNode]

    /// The connectors a move of components leaves joining two pages.
    public var splitConnectorIDs: [String]
}
