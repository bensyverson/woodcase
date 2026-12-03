//
//  EditPlanner+Pages.swift
//  Woodcase
//

import Foundation

public extension EditPlanner {
    /// Plans adding an empty page.
    ///
    /// Its id is random, so two writers adding a page never mint one id. A name may
    /// repeat, as Pen allows, but not be blank: Pen renames a blank page on save.
    ///
    /// ```swift
    /// let plan = try EditPlanner.planAddPage(name: "Parts", in: document)
    /// try session.submit(.local(LocalEdit(operations: plan.operations)))
    /// ```
    ///
    /// - Parameters:
    ///   - name: The page's name.
    ///   - index: Its position among the pages, or `nil` to append.
    ///   - document: The document, as it stands.
    /// - Returns: The insert, and the new page's id.
    /// - Throws: ``EditRefusal`` for a blank name or a position past the pages.
    static func planAddPage(
        name: String, at index: Int? = nil, in document: EditableDocument
    ) throws(EditRefusal) -> PageAdditionPlan {
        try requireName(name, in: document)
        let pageID = PenID.generate(avoiding: document.idsInUse.union(document.allNodeIDs).union(document.pageIDs))
        let operation = EditOperation.insertPage(EditOperation.InsertPage(page: PenPage(id: pageID, name: name), index: index))
        try check(operation, address: name, in: document)
        return PageAdditionPlan(operations: [operation], pageID: pageID)
    }

    /// Plans renaming a page, its other keys kept.
    ///
    /// - Parameters:
    ///   - pageID: The page.
    ///   - name: Its new name, which may repeat another page's.
    ///   - document: The document, as it stands.
    /// - Returns: The edit.
    /// - Throws: ``EditRefusal`` for a blank name or a page the document does not hold.
    static func planRenamePage(
        _ pageID: String, name: String, in document: EditableDocument
    ) throws(EditRefusal) -> [EditOperation] {
        try requireName(name, in: document)
        let page = try requiredPage(pageID, in: document)
        let operation = EditOperation.updatePage(EditOperation.UpdatePage(pageID: pageID, name: name, extras: page.extras))
        try check(operation, address: pageID, in: document)
        return [operation]
    }

    /// Plans moving a page among the pages.
    ///
    /// - Parameters:
    ///   - pageID: The page.
    ///   - index: Its final position.
    ///   - document: The document, as it stands.
    /// - Returns: The edit.
    /// - Throws: ``EditRefusal`` for a page the document does not hold or a position past
    ///   the pages.
    static func planMovePage(
        _ pageID: String, to index: Int, in document: EditableDocument
    ) throws(EditRefusal) -> [EditOperation] {
        let operation = EditOperation.movePage(EditOperation.MovePage(pageID: pageID, index: index))
        try check(operation, address: pageID, in: document)
        return [operation]
    }
}

extension EditPlanner {
    /// The page an id names, or the refusal.
    static func requiredPage(_ pageID: String, in document: EditableDocument) throws(EditRefusal) -> EditablePage {
        guard let page = document.page(id: pageID) else {
            throw EditRefusal(EditingError.pageNotFound(id: pageID), address: pageID, in: document)
        }
        return page
    }

    /// Runs the document's own checks on one edit, as a refusal.
    private static func check(
        _ operation: EditOperation, address: String, in document: EditableDocument
    ) throws(EditRefusal) {
        do {
            try document.validate(operation)
        } catch {
            throw EditRefusal(error, address: address, in: document)
        }
    }

    /// Refuses a blank name, where a page is authored.
    private static func requireName(_ name: String, in document: EditableDocument) throws(EditRefusal) {
        guard name.allSatisfy(\.isWhitespace) else { return }
        throw EditRefusal(BatchError.blankPageName, address: name, in: document)
    }
}
