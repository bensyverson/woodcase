//
//  PageMovePlan.swift
//  Woodcase
//

import Foundation

/// What ``EditPlanner/planMove(nodeIDs:toPage:at:in:layout:)`` decided: the edits, and
/// what they do beyond moving the nodes.
public struct PageMovePlan: Friendly {
    /// Creates a plan.
    ///
    /// - Parameters:
    ///   - operations: The edits.
    ///   - placed: The moved boards given a new place, as they will be.
    ///   - splitConnectorIDs: The connectors the move leaves joining two pages.
    public init(operations: [EditOperation], placed: [PenNode] = [], splitConnectorIDs: [String] = []) {
        self.operations = operations
        self.placed = placed
        self.splitConnectorIDs = splitConnectorIDs
    }

    /// The edits to submit as one.
    public var operations: [EditOperation]

    /// The moved boards given a new place, so they cover no board of the page they
    /// arrive on, each as it will be.
    public var placed: [PenNode]

    /// The connectors the move leaves joining two pages, which draws nothing.
    public var splitConnectorIDs: [String]
}
