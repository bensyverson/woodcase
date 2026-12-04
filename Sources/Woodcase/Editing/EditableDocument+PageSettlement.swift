//
//  EditableDocument+PageSettlement.swift
//  Woodcase
//

import Foundation

/// Bringing the flat store's pages, and the place of a node among them, into line with a
/// collaborative document's replica.
///
/// The invariants hold after every change and are read from replica state alone: at least
/// one page shows, every node is under a page that shows, and an id is a page or a node,
/// never both. A node whose parent the tree names a live container sits in it, and one
/// whose parent is a page that shows sits on it. Any other — its parent deleted or
/// retyped to a leaf, its page deleted — goes to the nearest page that shows up its
/// parent chain in the tree, else the first.
extension EditableDocument {
    /// Where a node stands: inside a node, or at the top level of a page.
    enum SettledParent: Friendly {
        /// A child of this node.
        case node(String)
        /// A board of this page.
        case page(String)

        /// The parent node, or `nil` for a board.
        var nodeID: String? {
            if case let .node(id) = self {
                id
            } else {
                nil
            }
        }
    }

    /// Rebuilds the page list from the replica (``CRDTDocument/derivedPages``), noting the
    /// pages in a journal first.
    ///
    /// A page that stays keeps its boards; the boards of one that no longer shows wait on
    /// the first page for the reconciliation that follows to place them.
    ///
    /// - Parameter journal: The journal of the change.
    func settlePageList(journal: inout FlatStoreJournal) {
        guard let crdtDocument else { return }
        let derived = crdtDocument.derivedPages
        guard derived != pages.map(\.header) else { return }
        journal.notePages(in: self)
        let first = firstPageID
        let held = Dictionary(pages.map { ($0.id, $0.rootIDs) }, uniquingKeysWith: { one, _ in one })
        var settled = derived.map { page in
            EditablePage(id: page.id, name: page.name, extras: page.extras, rootIDs: held[page.id] ?? [])
        }
        let shown = Set(derived.map(\.id))
        let waiting = pages.filter { !shown.contains($0.id) }.flatMap(\.rootIDs)
        for nodeID in waiting {
            journal.noteParent(of: nodeID, in: self)
        }
        settled[0].rootIDs += waiting
        for page in pages.map(\.id) + settled.map(\.id) {
            _revisionCache?.forgetPage(page)
        }
        if shown != Set(pages.map(\.id)) || settled[0].id != first {
            journal.repaged = true
        }
        pages = settled
        rootPages = Self.rootIndex(of: settled)
        // A host that draws the first page has no node marked to tell it the page
        // changed under it.
        if firstPageID != first {
            _layoutCache?.invalidateAll()
        }
    }

    /// Where a node stands, as the replica settles it against the pages the flat store
    /// shows.
    ///
    /// - Parameters:
    ///   - nodeID: The node.
    ///   - crdt: The replica.
    ///   - shown: The ids of the pages the flat store shows.
    /// - Returns: The place.
    func settledParent(of nodeID: String, crdt: CRDTDocument, shown: Set<String>) -> SettledParent {
        let candidate: String? = if let entry = crdt.treeMove.parentMap[nodeID] {
            entry
        } else {
            // A node the tree has never placed keeps its flat-store place.
            parents[nodeID] ?? rootPages[nodeID]
        }
        if let candidate, !crdt.tombstones.contains(candidate), nodes[candidate]?.kind.canHaveChildren == true {
            return .node(candidate)
        }
        var seen: Set<String> = []
        var next = candidate
        while let id = next, seen.insert(id).inserted {
            if shown.contains(id) {
                return .page(id)
            }
            next = crdt.treeMove.parentMap[id] ?? nil
        }
        return .page(firstPageID)
    }

    /// What one of the replica's lists reads as holding in the flat store: the pages,
    /// a page's boards or a node's children.
    ///
    /// - Parameter listID: The list.
    /// - Returns: The ids, in order.
    func replicatedList(_ listID: String) -> [String] {
        if listID == CRDTDocument.rootListID {
            return pages.map(\.id)
        }
        return page(id: listID)?.rootIDs ?? children[listID] ?? []
    }
}
