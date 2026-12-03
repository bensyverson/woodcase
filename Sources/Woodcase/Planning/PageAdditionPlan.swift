//
//  PageAdditionPlan.swift
//  Woodcase
//

import Foundation

/// What ``EditPlanner/planAddPage(name:at:in:)`` decided: the edit, and the new page's id.
public struct PageAdditionPlan: Friendly {
    /// Creates a plan.
    ///
    /// - Parameters:
    ///   - operations: The edits.
    ///   - pageID: The new page's id.
    public init(operations: [EditOperation], pageID: String) {
        self.operations = operations
        self.pageID = pageID
    }

    /// The edits to submit as one.
    public var operations: [EditOperation]

    /// The new page's id.
    public var pageID: String
}
