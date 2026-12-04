//
//  CRDTStateTransfer+Validation.swift
//  Woodcase
//

import Foundation

public extension CRDTStateTransfer {
    /// Checks a transfer another peer sent before a replica joins from it.
    ///
    /// The snapshot is checked as ``CRDTSnapshot/validate()`` checks it. The document
    /// must hold no id twice, across all its pages, since the flat store would drop one,
    /// and no ``CRDTDocument/rootListID``; its pages must be the ones the snapshot shows,
    /// headers included; and it must hold no page or node the snapshot has deleted, the
    /// kept page aside — each of the last two a sign the two were not taken together. A
    /// donor's pages are read from its replica's state, whatever order that arrived in.
    /// Nothing is asked of tree parents: a peer's faulty move sits in an honest donor's
    /// log, and the replica settles it.
    ///
    /// - Throws: The ``RemoteInputError`` that refused it.
    func validate() throws(RemoteInputError) {
        try snapshot.validate()
        var held = Set<String>()
        var pending = document.pages.flatMap(\.children)
        var ids = document.pages.map(\.id)
        while let node = pending.popLast() {
            ids.append(node.id)
            pending += node.kind.inlineChildren
        }
        if ids.contains(CRDTDocument.rootListID) {
            throw .invalidPageID(CRDTDocument.rootListID)
        }
        for id in ids where !held.insert(id).inserted {
            throw .transferRepeatsID(id)
        }
        let replica = try CRDTDocument(from: snapshot, peerID: snapshot.peerID)
        let derived = replica.derivedPages
        let state = derived.map(\.id)
        guard document.pages.map(\.id) == state else {
            throw .transferPagesDisagree(document: document.pages.map(\.id), state: state)
        }
        for (page, shown) in zip(document.pages, derived) where page.name != shown.name || page.extras != shown.extras {
            throw .transferPageHeaderDisagrees(pageID: page.id)
        }
        if let deleted = ids.first(where: { snapshot.tombstones.contains($0) && !replica.isKeptPage($0) }) {
            throw .transferDisagrees(nodeID: deleted)
        }
    }
}
