//
//  EditableDocument+CollaborativeRemoval.swift
//  Woodcase
//

import Foundation

/// The collaborative edits that remove many things at once. Each is judged once, over
/// everything it removes, and then sent as primitives that are not judged again: a state
/// the sequence only passes through — a component gone before the instance beside it —
/// is not one the author asked for.
extension EditableDocument {
    /// Deletes a page in collaborative mode: the detaches the delete asks for, a delete
    /// per node on the page, then the page's own delete.
    ///
    /// - Parameter op: The delete, already validated.
    /// - Returns: The operations to replicate.
    /// - Throws: Whatever a detach throws.
    func applyLocalDeletePage(_ op: EditOperation.DeletePage) throws -> [CRDTOperation] {
        guard let crdtDocument else { return [] }
        let plans = try detachPlans(deletingPage: op)
        let fills = fillDetaches(deletingPage: op, besides: plans)
        var ops = try applyLocalDetaches(plans: plans, fills: fills)
        for boardID in rootIDs(onPage: op.pageID) {
            ops += removeUnjudged(boardID)
        }
        var journal = FlatStoreJournal()
        journal.notePages(in: self)
        ops += crdtDocument.processLocalDeletePage(op.pageID)
        settleLocalEdit(journal)
        return ops
    }

    /// Deletes a node and everything under it without the instance guard, which the edit
    /// this is part of has already passed as a whole.
    ///
    /// - Parameter nodeID: The node.
    /// - Returns: The operations to replicate.
    func removeUnjudged(_ nodeID: String) -> [CRDTOperation] {
        guard let crdtDocument, nodes[nodeID] != nil else { return [] }
        let operation = EditOperation.deleteNode(EditOperation.DeleteNode(nodeID: nodeID))
        let ops = crdtDocument.processLocal(operation: operation, document: self)
        var journal = FlatStoreJournal()
        journal.noteFootprint(of: operation, in: self)
        let removed = descendantIDs(of: nodeID)
        invalidatingCaches(touching: removed) {
            removeSubtree(nodeID)
        }
        settleChildListDeclarations(after: journal)
        settleLocalEdit(journal)
        return ops
    }
}
