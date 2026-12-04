//
//  CRDTDocument+RemotePages.swift
//  Woodcase
//

import Foundation

/// Applying a peer's page operations, and the delete both kinds of id share.
///
/// None is refused for the state it finds: whatever arrived first, the registers end the
/// same, and the flat store is settled from them
/// (``EditableDocument/reconcileChildrenWithParents(after:)``).
extension CRDTDocument {
    /// Applies a peer's page create.
    ///
    /// - Parameters:
    ///   - p: The operation's parameters.
    ///   - timestamp: Its timestamp.
    ///   - document: The flat store.
    /// - Returns: The mutations: a node the id named gone, the pages settled, and what
    ///   the create's tree move placed anew.
    func processRemoteCreatePage(
        _ p: CRDTOperation.CreatePage, timestamp: Timestamp, document: EditableDocument
    ) -> [DocumentMutation]? {
        let held = tombstones.contains(p.pageID) ? nil : document.nodes[p.pageID]
        let oldParentMap = treeMove.parentMap
        recordCreatePage(p.pageID, name: p.name, extras: p.extras, at: timestamp, holding: held)
        let removal: [DocumentMutation] = document.nodes[p.pageID] != nil && isPage(p.pageID)
            ? [.removeNode(nodeID: p.pageID), .removeParent(nodeID: p.pageID)]
            : []
        return removal + [.settlePages] + placementMutations(since: oldParentMap, document: document)
    }

    /// Applies a peer's page delete. Its boards are deleted by their own operations.
    ///
    /// - Parameters:
    ///   - p: The operation's parameters.
    ///   - timestamp: Its timestamp.
    ///   - document: The flat store.
    /// - Returns: The mutations, or `nil` when the delete lost.
    func processRemoteDeletePage(
        _ p: CRDTOperation.DeletePage, timestamp: Timestamp, document: EditableDocument
    ) -> [DocumentMutation]? {
        processRemoteDelete(of: p.pageID, at: timestamp, document: document)
    }

    /// Applies a peer's write to a page's header: the record takes it whether or not the
    /// page is live.
    ///
    /// - Parameters:
    ///   - p: The operation's parameters.
    ///   - timestamp: Its timestamp.
    /// - Returns: The mutations: the pages settled.
    func processRemoteSetPageProperty(
        _ p: CRDTOperation.SetPageProperty, timestamp: Timestamp
    ) -> [DocumentMutation]? {
        recordPageProperty(p.write, of: p.pageID, at: timestamp)
        return [.settlePages]
    }

    /// Takes a delete of an id into its existence register, which nodes and pages share.
    ///
    /// Only the id named is removed, never what it holds: the originator deletes each
    /// descendant itself, so cascading here would delete twice, and could take nodes a
    /// concurrent peer moved in.
    ///
    /// - Parameters:
    ///   - id: The deleted node or page.
    ///   - timestamp: The delete's timestamp.
    ///   - document: The flat store.
    /// - Returns: The mutations, or `nil` when the delete changes nothing the flat store
    ///   shows. A delete older than the id's latest create or delete loses to it: an
    ///   undone delete's node stays back.
    func processRemoteDelete(
        of id: String, at timestamp: Timestamp, document: EditableDocument
    ) -> [DocumentMutation]? {
        guard postdatesExistence(of: id, at: timestamp) else { return nil }
        let wasDeleted = tombstones.contains(id)
        recordExistence(of: id, alive: false, at: timestamp, holding: wasDeleted ? nil : document.nodes[id])
        var mutations: [DocumentMutation] = []
        if !wasDeleted, document.nodes[id] != nil || !isPage(id) {
            mutations += [.removeNode(nodeID: id), .removeParent(nodeID: id)]
        }
        // Which page is kept goes by the newest delete, a repeated one included.
        if isPage(id) {
            mutations.append(.settlePages)
        }
        return mutations.isEmpty ? nil : mutations
    }
}
