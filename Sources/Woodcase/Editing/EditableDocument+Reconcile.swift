//
//  EditableDocument+Reconcile.swift
//  Woodcase
//

import Foundation

extension EditableDocument {
    /// Ensures the ``children`` map is consistent with the ``parents`` map.
    ///
    /// After tree move operations, the list CRDTs (RGA) may have accepted
    /// operations that the tree move CRDT rejected. This method removes
    /// nodes from children lists that don't match their actual parent,
    /// and ensures each node appears in its correct parent's children list.
    ///
    /// This whole-document pass is the definition a remote batch's own reconciliation,
    /// ``reconcileChildrenWithParents(after:)``, reproduces over what the batch wrote, and
    /// the oracle the reconciliation fuzz holds it to. It names no subjects — it may
    /// reparent or reorder anywhere in the document — so it drops the whole revision and
    /// expansion caches and the kept snapshot trees, and asks for a full layout pass. Only a
    /// local edit the CRDT logged but the flat store refused, which ``applyLocal(_:)``
    /// guards against, still runs it.
    func reconcileChildrenWithParents() {
        var journal = FlatStoreJournal()
        reconcileWholeDocument(journal: &journal)
    }

    /// The whole-document pass, noting in a journal every parent link, children list and
    /// root order it changes, so a probe reading the journal sees them.
    ///
    /// - Parameter journal: The journal of the change the pass closes.
    func reconcileWholeDocument(journal: inout FlatStoreJournal) {
        _revisionCache?.invalidateAll()
        _expansionCache?.invalidateAll()
        _overrideKeys.removeAll()
        _layoutCache?.invalidateAll()
        _materializedRoots.forgetAll()
        if let crdtDocument {
            reconcileCRDT(crdtDocument, journal: &journal)
        } else {
            reconcileNonCRDT()
        }
    }

    /// CRDT-mode reconciliation. The pages come from the replica, each node's place from
    /// the tree move CRDT (``settledParent(of:crdt:shown:)``), and order from the RGA
    /// lists.
    private func reconcileCRDT(_ crdtDocument: CRDTDocument, journal: inout FlatStoreJournal) {
        settlePageList(journal: &journal)
        let shown = pageIDs

        // Step 1: Determine the correct place of every live node.
        var expectedChildSets: [String: Set<String>] = [:]
        var expectedBoards: [String: Set<String>] = [:]
        for nodeID in Array(nodes.keys) {
            let place = settledParent(of: nodeID, crdt: crdtDocument, shown: shown)
            if parents[nodeID] != place.nodeID {
                journal.noteParent(of: nodeID, in: self)
                parents[nodeID] = place.nodeID
            }
            switch place {
            case let .node(parentID): expectedChildSets[parentID, default: []].insert(nodeID)
            case let .page(pageID): expectedBoards[pageID, default: []].insert(nodeID)
            }
        }

        // Step 2: Rebuild each page's boards from its RGA list, filtered and
        // deduplicated; those the list does not cover follow, sorted, so all peers
        // produce the same order.
        for page in pages.map(\.id) {
            let expected = expectedBoards[page] ?? []
            var seen = Set<String>()
            var order = (crdtDocument.childrenLists[page]?.elements ?? []).filter {
                expected.contains($0) && seen.insert($0).inserted
            }
            order += expected.subtracting(seen).sorted()
            if rootIDs(onPage: page) != order {
                journal.notePages(in: self)
                setRoots(order, onPage: page)
            }
        }
        rootPages = Self.rootIndex(of: pages)

        // Step 3: Rebuild children maps from per-parent RGA lists
        var newChildren: [String: [String]] = [:]
        for (listID, list) in crdtDocument.childrenLists {
            guard let expectedSet = expectedChildSets[listID] else { continue }
            var seen = Set<String>()
            let ordered = list.elements.filter { childID in
                expectedSet.contains(childID) && seen.insert(childID).inserted
            }
            if !ordered.isEmpty {
                newChildren[listID] = ordered
            }
            expectedChildSets[listID] = expectedSet.subtracting(seen)
        }
        // Handle children not covered by RGA lists (sorted for determinism)
        for (parentID, remaining) in expectedChildSets where !remaining.isEmpty {
            for childID in remaining.sorted() {
                newChildren[parentID, default: []].append(childID)
            }
        }
        // A live container holding nothing writes `"children": []` as its declaration
        // register says, or as it came, so every replica agrees on the bytes.
        let declarable = Set(children.keys).union(crdtDocument.childListDeclarations.keys)
        for parentID in declarable where newChildren[parentID] == nil && declaresChildList(parentID, crdt: crdtDocument) {
            newChildren[parentID] = []
        }
        for parentID in Set(children.keys).union(newChildren.keys) where children[parentID] != newChildren[parentID] {
            journal.noteChildren(of: parentID, in: self)
        }
        children = newChildren
    }

    /// Non-CRDT reconciliation. Simple filter and ensure consistency.
    private func reconcileNonCRDT() {
        for (nodeID, parentID) in parents {
            if nodes[parentID] == nil {
                parents[nodeID] = nil
            }
        }

        var expectedChildSets: [String: Set<String>] = [:]
        var expectedRootSet = Set<String>()
        for nodeID in nodes.keys {
            if let parentID = parents[nodeID] {
                expectedChildSets[parentID, default: []].insert(nodeID)
            } else {
                expectedRootSet.insert(nodeID)
            }
        }

        for (parentID, childIDs) in children {
            guard nodes[parentID] != nil else {
                children[parentID] = nil
                continue
            }
            // An emptied list stays declared, as it does for a local delete or move.
            var seen = Set<String>()
            children[parentID] = childIDs.filter { parents[$0] == parentID && seen.insert($0).inserted }
        }

        var seenRoot = Set<String>()
        for page in pages {
            setRoots(page.rootIDs.filter { nodeID in
                parents[nodeID] == nil && nodes[nodeID] != nil && seenRoot.insert(nodeID).inserted
            }, onPage: page.id)
        }

        for (parentID, childSet) in expectedChildSets {
            for childID in childSet {
                if children[parentID] == nil {
                    children[parentID] = [childID]
                } else if !children[parentID]!.contains(childID) {
                    children[parentID]!.append(childID)
                }
            }
        }
        for nodeID in expectedRootSet.sorted() where rootPages[nodeID] == nil {
            addRoot(nodeID, toPage: nil)
        }
    }
}
