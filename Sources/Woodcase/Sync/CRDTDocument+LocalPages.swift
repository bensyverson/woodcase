//
//  CRDTDocument+LocalPages.swift
//  Woodcase
//

import Foundation

/// Translating local page operations into replicated ones.
///
/// A page delete is not translated here: ``EditableDocument/applyLocal(_:)`` judges it
/// once and sends its detaches and node deletes first, then ``processLocalDeletePage(_:)``.
extension CRDTDocument {
    /// Creates a page — its header, its place among the pages — and then its boards
    /// under it, each as an insert of a node.
    ///
    /// - Parameters:
    ///   - op: The insert, already validated.
    ///   - document: The flat store, before the edit.
    /// - Returns: The operations to replicate.
    func processLocalInsertPage(_ op: EditOperation.InsertPage, document: EditableDocument) -> [CRDTOperation] {
        let page = op.page
        var ops = deletingEntries(for: page.id)
        let create = makeOp(.createPage(CRDTOperation.CreatePage(pageID: page.id, name: page.name, extras: page.extras)))
        ops.append(create)
        recordCreatePage(page.id, name: page.name, extras: page.extras, at: create.id)

        // The kept page is shown but deleted, so it is no sibling the new one goes among.
        let others = document.pages.map(\.id).filter { $0 != page.id && !isKeptPage($0) }
        let placed = placement(at: op.index.map { min($0, others.count) }, in: Self.rootListID, among: others)
        ops += placed.operations
        ops.append(insertingEntry(for: page.id, in: Self.rootListID, after: placed.after))

        // Appended one after another, each goes after the one before it.
        for board in page.children {
            ops += processLocalInsert(
                EditOperation.InsertNode(node: board, parentID: nil, pageID: page.id), document: document
            )
        }
        return ops
    }

    /// Deletes a page whose boards are already deleted, and its entry among the pages.
    ///
    /// - Parameter pageID: The page.
    /// - Returns: The operations to replicate.
    func processLocalDeletePage(_ pageID: String) -> [CRDTOperation] {
        let delete = makeOp(.deletePage(CRDTOperation.DeletePage(pageID: pageID)))
        recordExistence(of: pageID, alive: false, at: delete.id, holding: nil)
        return [delete] + deletingEntries(for: pageID)
    }

    /// Moves a page's entry among the pages.
    ///
    /// - Parameters:
    ///   - op: The move, already validated.
    ///   - document: The flat store, before the edit.
    /// - Returns: The operations to replicate.
    func processLocalMovePage(_ op: EditOperation.MovePage, document: EditableDocument) -> [CRDTOperation] {
        guard document.pageIndex(of: op.pageID) != op.index else { return [] }
        let others = document.pages.map(\.id).filter { $0 != op.pageID }
        let placed = placement(at: op.index, in: Self.rootListID, among: others)
        return placed.operations + movingEntry(for: op.pageID, from: Self.rootListID, to: Self.rootListID, after: placed.after)
    }

    /// Writes the header fields a page update changes.
    ///
    /// - Parameters:
    ///   - op: The update, already validated.
    ///   - document: The flat store, before the edit.
    /// - Returns: One operation per field changed.
    func processLocalUpdatePage(_ op: EditOperation.UpdatePage, document: EditableDocument) -> [CRDTOperation] {
        guard let page = document.page(id: op.pageID) else { return [] }
        var writes: [CRDTOperation.PageHeaderWrite] = []
        if page.name != op.name {
            writes.append(.name(op.name))
        }
        if page.extras != op.extras {
            writes.append(.extras(op.extras))
        }
        return writes.map { write in
            let crdtOp = makeOp(.setPageProperty(CRDTOperation.SetPageProperty(pageID: op.pageID, write: write)))
            recordPageProperty(write, of: op.pageID, at: crdtOp.id)
            return crdtOp
        }
    }

    /// Records the state a page create writes: the page's tree place, existence, kind and
    /// header.
    ///
    /// - Parameters:
    ///   - pageID: The page.
    ///   - name: Its name.
    ///   - extras: Its unmodeled keys.
    ///   - timestamp: The create's timestamp.
    ///   - node: The node the flat store holds under the id, or `nil` for none.
    func recordCreatePage(
        _ pageID: String, name: String?, extras: PenExtras, at timestamp: Timestamp, holding node: PenNode? = nil
    ) {
        treeMove.applyMove(TreeMoveCRDT.MoveOp(timestamp: timestamp, nodeID: pageID, newParentID: nil))
        recordKind(.page, of: pageID, at: timestamp)
        recordPageHeader(of: pageID, name: name, extras: extras, at: timestamp)
        if postdatesExistence(of: pageID, at: timestamp) {
            recordExistence(of: pageID, alive: true, at: timestamp, holding: node)
        }
    }
}
