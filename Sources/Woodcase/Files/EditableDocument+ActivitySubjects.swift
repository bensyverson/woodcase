//
//  EditableDocument+ActivitySubjects.swift
//  Woodcase
//

import Foundation

/// How an activity row names what an operation touched, pages included.
extension EditableDocument {
    /// The ids a row names for an operation about to be applied:
    /// ``ActivityEvent/nodeIDs(touchedBy:)``, then for a board moving to another page the
    /// destination page. An ordinary top-level edit names no page.
    ///
    /// - Parameter operation: The operation, before it is applied.
    /// - Returns: The ids, the subject first.
    func activitySubjects(of operation: EditOperation) -> [String] {
        let touched = ActivityEvent.nodeIDs(touchedBy: operation)
        guard case let .moveNode(move) = operation, move.newParentID == nil, let page = move.pageID,
              page != pageID(containing: move.nodeID)
        else { return touched }
        return touched + [page]
    }

    /// The name path a row records for an id: a page's name for a page id.
    ///
    /// - Parameter id: A node or page id.
    /// - Returns: The path.
    func activityPath(of id: String) -> String {
        if let page = page(id: id) {
            return page.name ?? id
        }
        return namePath(of: id)
    }
}
