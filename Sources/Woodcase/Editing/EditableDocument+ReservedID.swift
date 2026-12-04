//
//  EditableDocument+ReservedID.swift
//  Woodcase
//

import Foundation

/// The one id collaboration keeps for itself: ``CRDTDocument/rootListID``, which names
/// the replica's list of pages. A page or a node under it would share that list.
///
/// A file may hold it, so such a document edits alone as any other; it cannot be shared.
extension EditableDocument {
    /// Whether a page or a node of the document is under the reserved id.
    var holdsReservedID: Bool {
        nodes[CRDTDocument.rootListID] != nil || pageIndex(of: CRDTDocument.rootListID) != nil
    }

    /// Refuses to share a document that holds the reserved id.
    ///
    /// - Throws: ``EditingError/invalidNodeID(id:)``.
    func refuseReservedID() throws(EditingError) {
        guard !holdsReservedID else { throw .invalidNodeID(id: CRDTDocument.rootListID) }
    }

    /// Refuses a collaborative edit of a document that holds the reserved id, or one that
    /// would write a node under it. A page under it is refused with the page's own guards.
    ///
    /// - Parameter operation: The local operation.
    /// - Throws: ``EditingError/invalidNodeID(id:)``.
    func refuseReservedID(in operation: EditOperation) throws(EditingError) {
        try refuseReservedID()
        let written: [PenNode] = switch operation {
        case let .insertNode(op): [op.node]
        case let .replaceSubtree(op): op.node.kind.inlineChildren
        case let .insertPage(op): op.page.children
        default: []
        }
        if written.flatMap(collectInsertedIDs(in:)).contains(CRDTDocument.rootListID) {
            throw .invalidNodeID(id: CRDTDocument.rootListID)
        }
    }
}
