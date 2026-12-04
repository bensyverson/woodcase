//
//  EditableDocument+RemoteReconcile.swift
//  Woodcase
//

import Foundation

/// The reconciliation that closes a remote batch, settled over what the batch wrote.
///
/// ``reconcileChildrenWithParents()`` re-derives every parent link and every children
/// list from the CRDT, which costs the whole document per batch — and a collaborator's
/// recolor is a batch. But when the flat store a batch starts from already agrees with
/// the CRDT, only what the batch touched can disagree afterwards: the nodes whose parent
/// link it wrote, created or removed (and the children a created or removed node takes or
/// leaves), the lists it wrote, the lists those nodes leave and join, and the root order.
/// The ``FlatStoreJournal`` names all of them. This settles exactly those, by the same
/// rules the whole-document pass applies, and leaves everything else alone — so it agrees
/// with the whole-document pass on every key, which the reconciliation fuzz checks after
/// every batch.
///
/// A local edit can leave its own footprint disagreeing with the CRDT: one that brings a
/// container back — an undone delete, a retype from a leaf — finds children there that
/// peers put in it, which the flat store held at the root while it was gone.
/// ``applyLocal(_:)`` settles the edit's footprint as soon as it applies
/// (``settleLocalEdit(_:)``), so the author's store agrees with the CRDT after every
/// change, as its peers' do.
extension EditableDocument {
    /// The placement a footprint settles to, where it differs from the flat store.
    struct SettledPlacement {
        /// Nodes whose parent link changes, with the new parent.
        var parents: [String: String?] = [:]

        /// Parents whose children list changes, with the new list: `nil` for none.
        var children: [String: [String]?] = [:]

        /// Pages whose boards change, with the new list.
        var boards: [String: [String]] = [:]

        /// Whether the flat store already agrees.
        var isEmpty: Bool {
            parents.isEmpty && children.isEmpty && boards.isEmpty
        }

        /// The nodes a cache rule must weigh: every node placed and every list rewritten.
        var subjects: [String] {
            Array(parents.keys) + Array(children.keys) + boards.values.flatMap(\.self)
        }
    }

    /// Settles the placement a remote batch touched against the CRDT, noting every write
    /// in the journal and keeping the caches in step — the layout cache included, which
    /// records the spines of every node it places and every list it rewrites.
    ///
    /// A batch that moved nothing — property writes, document tables — returns at once.
    /// A batch that created or removed a node also reads the tree CRDT's parent map once,
    /// for the nodes that name it as their parent, which nothing else indexes.
    ///
    /// - Parameter journal: The batch's journal, which this extends with its own writes.
    func reconcileChildrenWithParents(after journal: inout FlatStoreJournal) {
        guard let crdtDocument else { return reconcileChildrenWithParents() }
        guard !journal.movesNothing(in: self) else { return }
        if journal.pages != nil {
            settlePageList(journal: &journal)
        }
        write(settledPlacement(after: journal, crdt: crdtDocument), journal: &journal)
    }

    /// Settles a local edit's footprint against the CRDT, once the edit has applied.
    ///
    /// What this writes is no part of the operation, so it is noted in
    /// ``_localSettlement`` for a session to report.
    ///
    /// - Parameter footprint: The local edit's footprint.
    func settleLocalEdit(_ footprint: FlatStoreJournal) {
        guard let crdtDocument, !footprint.movesNothing(in: self) else { return }
        var footprint = footprint
        var written = _localSettlement
        if footprint.pages != nil {
            // The session reports what settling the pages writes, beyond the edit.
            if crdtDocument.derivedPages != pages.map(\.header) {
                written.notePages(in: self)
            }
            settlePageList(journal: &footprint)
        }
        write(settledPlacement(after: footprint, crdt: crdtDocument), journal: &written)
        _localSettlement = written
    }

    /// Writes a settled placement into the flat store, noting each write in a journal
    /// first and keeping the caches in step.
    private func write(_ settled: SettledPlacement, journal: inout FlatStoreJournal) {
        guard !settled.isEmpty else { return }
        invalidatingCaches(touching: settled.subjects) {
            invalidatingLayout(structurallyTouching: settled.subjects) {
                for (nodeID, parent) in settled.parents {
                    journal.noteParent(of: nodeID, in: self)
                    parents[nodeID] = parent
                }
                for (parentID, list) in settled.children {
                    journal.noteChildren(of: parentID, in: self)
                    children[parentID] = list
                }
                if !settled.boards.isEmpty {
                    journal.notePages(in: self)
                }
                for (pageID, boards) in settled.boards.sorted(by: { $0.key < $1.key }) {
                    setRoots(boards, onPage: pageID)
                }
            }
        }
    }

    /// What the footprint a journal names settles to, where that differs from the store.
    private func settledPlacement(after journal: FlatStoreJournal, crdt: CRDTDocument) -> SettledPlacement {
        let shown = pageIDs
        let moved = nodesToPlace(after: journal, crdt: crdt)
        var settled = SettledPlacement()
        var resolved: [String: SettledParent] = [:]
        var arrivals: [SettledParent: [String]] = [:]
        var lists = Set(journal.children.keys)
        var touchesPages = journal.pages != nil
        for (id, before) in journal.nodes
            where (before == nil) != (nodes[id] == nil) || crdt.tombstones.contains(id) || changesCapacity(id, from: before)
        {
            lists.insert(id)
        }
        for nodeID in moved {
            if let parentBefore = parents[nodeID] {
                lists.insert(parentBefore)
            } else {
                touchesPages = true
            }
            guard nodes[nodeID] != nil else { continue }
            let place = settledParent(of: nodeID, crdt: crdt, shown: shown)
            resolved[nodeID] = place
            arrivals[place, default: []].append(nodeID)
            if let parent = place.nodeID {
                lists.insert(parent)
            } else {
                touchesPages = true
            }
            if parents[nodeID] != place.nodeID {
                settled.parents[nodeID] = .some(place.nodeID)
            }
        }
        let place: (String) -> SettledParent? = { nodeID in
            resolved[nodeID] ?? self.parents[nodeID].map(SettledParent.node) ?? self.rootPages[nodeID].map(SettledParent.page)
        }
        for parentID in lists {
            let list = settledChildren(
                of: parentID, journal: journal, arrivals: arrivals[.node(parentID)] ?? [], crdt: crdt, place: place
            )
            if children[parentID] != list {
                settled.children[parentID] = .some(list)
            }
        }
        guard touchesPages else { return settled }
        // Every page's boards: a board may have left any of them.
        let before = journal.pages?.flatMap(\.rootIDs) ?? []
        for page in pages {
            let listed = crdt.childrenLists[page.id]?.elements ?? []
            let candidates = before + page.rootIDs + listed + (arrivals[.page(page.id)] ?? [])
            let boards = order(candidates, listed: listed) { place($0) == .page(page.id) }
            if page.rootIDs != boards {
                settled.boards[page.id] = boards
            }
        }
        return settled
    }

    /// The nodes whose parent must be resolved again: every one whose link the journal
    /// names or that it created, the children a removed or tombstoned node leaves, and
    /// every node the tree CRDT places under such a node. When the pages that show, or
    /// which is first, changed, every node.
    private func nodesToPlace(after journal: FlatStoreJournal, crdt: CRDTDocument) -> Set<String> {
        if journal.repaged || journal.pages.map({ Set($0.map(\.id)) != pageIDs || $0.first?.id != firstPageID }) == true {
            return Set(nodes.keys)
        }
        var moved = Set(journal.parents.keys)
        var parentsChanged = journal.unsettled
        for (id, before) in journal.nodes {
            let created = before == nil && nodes[id] != nil
            let removed = before != nil && nodes[id] == nil
            // A node its existence register says is deleted can no longer hold the
            // children it had.
            // Nor can one retyped to a leaf; one retyped to a container takes back the
            // children the tree places under it.
            guard created || removed || crdt.tombstones.contains(id) || changesCapacity(id, from: before)
            else { continue }
            if created {
                moved.insert(id)
            }
            parentsChanged.insert(id)
            if let leaving = journal.children[id] ?? nil {
                moved.formUnion(leaving)
            }
            if let holding = children[id] {
                moved.formUnion(holding)
            }
        }
        // With several pages, the page of a node that stands in no parent is read through
        // the chain above it, so a node that moves may take such a node along.
        let readsChains = pages.count > 1
        if readsChains {
            parentsChanged.formUnion(moved)
        }
        guard !parentsChanged.isEmpty else { return moved }
        var below: [String: [String]] = [:]
        for (nodeID, parent) in crdt.treeMove.parentMap {
            if let parent {
                below[parent, default: []].append(nodeID)
            }
        }
        var pending = Array(parentsChanged)
        var walked = Set<String>()
        while let id = pending.popLast() {
            guard walked.insert(id).inserted else { continue }
            for child in below[id] ?? [] {
                moved.insert(child)
                // A chain runs through every node below, whatever holds what.
                if readsChains {
                    pending.append(child)
                }
            }
        }
        return moved
    }

    /// Whether a node the journal names went from a kind that holds children to one that
    /// cannot, or back — a retype a collaborator's replacement wrote.
    private func changesCapacity(_ nodeID: String, from before: PenNode?) -> Bool {
        guard let before, let after = nodes[nodeID] else { return false }
        return before.kind.canHaveChildren != after.kind.canHaveChildren
    }

    /// A parent's children as the CRDT orders them: its list's live members that name it
    /// as their parent, then any it holds that the list does not, sorted; for a parent
    /// that holds nothing, `[]` or `nil` as it declares a list
    /// (``declaresChildList(_:crdt:)``); `nil` for one that is gone or is a leaf.
    private func settledChildren(
        of parentID: String,
        journal: FlatStoreJournal,
        arrivals: [String],
        crdt: CRDTDocument,
        place: (String) -> SettledParent?
    ) -> [String]? {
        guard nodes[parentID]?.kind.canHaveChildren == true else { return nil }
        let listed = crdt.childrenLists[parentID]?.elements ?? []
        let candidates = ((journal.children[parentID] ?? nil) ?? []) + (children[parentID] ?? []) + listed + arrivals
        let ordered = order(candidates, listed: listed) { place($0) == .node(parentID) }
        return ordered.isEmpty ? (declaresChildList(parentID, crdt: crdt) ? [] : nil) : ordered
    }

    /// Whether a live container holding no children declares an empty list: as its
    /// register says (``CRDTDocument/childListDeclarations``), or — for one no operation
    /// has declared or undeclared — as the flat store holds it, which is the declaration
    /// it came with.
    ///
    /// - Parameters:
    ///   - nodeID: The container's id.
    ///   - crdt: The CRDT state.
    /// - Returns: Whether it writes `"children": []`.
    func declaresChildList(_ nodeID: String, crdt: CRDTDocument) -> Bool {
        guard nodes[nodeID]?.kind.canHaveChildren == true else { return false }
        if let declaration = crdt.childListDeclaration(of: nodeID) {
            return declaration == .declared
        }
        return children[nodeID] != nil
    }

    /// Brings every empty list a local edit touched into line with its register, after
    /// the edit applied as it does outside a collaboration.
    ///
    /// A local edit keeps an emptied list declared; but a collaborator's newer
    /// ``CRDTOperation/DeclareChildren`` may have undeclared it while it still held
    /// children, and every replica that sees the list empty must then drop the key.
    ///
    /// - Parameter journal: The local edit's footprint.
    func settleChildListDeclarations(after journal: FlatStoreJournal) {
        guard let crdtDocument else { return }
        for parentID in journal.children.keys where (children[parentID] ?? []).isEmpty {
            let declared = declaresChildList(parentID, crdt: crdtDocument)
            guard declared != (children[parentID] != nil) else { continue }
            applyMutation(.declareChildren(nodeID: parentID, emptyChildren: declared ? .declared : .absent))
        }
    }

    /// The live candidates a parent holds, in the list's order and then sorted.
    private func order(_ candidates: [String], listed: [String], holds: (String) -> Bool) -> [String] {
        let expected = Set(candidates.filter { nodes[$0] != nil && holds($0) })
        var seen = Set<String>()
        let ordered = listed.filter { expected.contains($0) && seen.insert($0).inserted }
        return ordered + expected.subtracting(seen).sorted()
    }
}
