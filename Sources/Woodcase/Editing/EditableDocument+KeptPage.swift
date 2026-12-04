//
//  EditableDocument+KeptPage.swift
//  Woodcase
//

import Foundation

extension EditableDocument {
    /// The operation a file merge's operations need first when they add a page to a
    /// document showing its kept page (``CRDTDocument/isKeptPage(_:)``): an insert of
    /// the kept page over itself, which re-creates it for good.
    ///
    /// Without it the kept page would drop the moment the new page is live, with the file
    /// still holding it, and an operation naming it would find no page. A merge that
    /// removes the page deletes the re-created one like any other. The deleter's undo
    /// then finds the id taken.
    ///
    /// - Parameter operations: The merge's operations.
    /// - Returns: The insert, or `nil` when no page is kept or none is added.
    func keptPageRecreation(before operations: [EditOperation]) -> EditOperation? {
        guard let kept = pages.first(where: { isKeptPage($0.id) }) else { return nil }
        let addsAnother = operations.contains {
            if case let .insertPage(op) = $0 {
                op.page.id != kept.id
            } else {
                false
            }
        }
        return addsAnother ? .insertPage(EditOperation.InsertPage(page: kept.header)) : nil
    }
}
