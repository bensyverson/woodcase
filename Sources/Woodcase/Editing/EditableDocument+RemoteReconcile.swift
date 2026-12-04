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

        /// The new root order, when it changes.
        var rootOrder: [String]?

        /// Whether the flat store already agrees.
        var isEmpty: Bool {
            parents.isEmpty && children.isEmpty && rootOrder == nil
        }

        /// The nodes a cache rule must weigh: every node placed and every list rewritten.
        var subjects: [String] {
            Array(parents.keys) + Array(children.keys)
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
        var written = _localSettlement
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
                if let order = settled.rootOrder {
                    journal.noteChildren(of: nil, in: self)
                    setRoots(order, onPage: firstPageID)
                }
            }
        }
    }

    /// What the footprint a journal names settles to, where that differs from the store.
    private func settledPlacement(after journal: FlatStoreJournal, crdt: CRDTDocument) -> SettledPlacement {
        let moved = nodesToPlace(after: journal, crdt: crdt)
        var settled = SettledPlacement()
        var resolved: [String: String?] = [:]
        var arrivals: [String?: [String]] = [:]
        var lists = Set(journal.children.keys)
        var touchesRoot = journal.rootOrder != nil
        for (id, before) in journal.nodes
            where (before == nil) != (nodes[id] == nil) || crdt.tombstones.contains(id) || changesCapacity(id, from: before)
        {
            lists.insert(id)
        }
        for nodeID in moved {
            if let parentBefore = parents[nodeID] {
                lists.insert(parentBefore)
            } else {
                touchesRoot = true
            }
            guard nodes[nodeID] != nil else { continue }
            let parent = resolvedParent(of: nodeID, crdt: crdt)
            resolved[nodeID] = .some(parent)
            arrivals[parent, default: []].append(nodeID)
            if let parent {
                lists.insert(parent)
            } else {
                touchesRoot = true
            }
            if parents[nodeID] != parent {
                settled.parents[nodeID] = .some(parent)
            }
        }
        let parent: (String) -> String? = { nodeID in resolved[nodeID] ?? self.parents[nodeID] }
        for parentID in lists {
            let list = settledChildren(of: parentID, journal: journal, arrivals: arrivals[parentID] ?? [], crdt: crdt, parent: parent)
            if children[parentID] != list {
                settled.children[parentID] = .some(list)
            }
        }
        if touchesRoot {
            let order = settledRootOrder(journal: journal, arrivals: arrivals[nil] ?? [], crdt: crdt, parent: parent)
            if firstPageRootIDs != order {
                settled.rootOrder = order
            }
        }
        return settled
    }

    /// The nodes whose parent must be resolved again: every one whose link the journal
    /// names or that it created, the children a removed or tombstoned node leaves, and
    /// every node the tree CRDT places under such a node.
    private func nodesToPlace(after journal: FlatStoreJournal, crdt: CRDTDocument) -> Set<String> {
        var moved = Set(journal.parents.keys)
        var parentsChanged = Set<String>()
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
        guard !parentsChanged.isEmpty else { return moved }
        for (nodeID, parent) in crdt.treeMove.parentMap {
            if let parent, parentsChanged.contains(parent) {
                moved.insert(nodeID)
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

    /// A node's parent as the CRDT settles it: the tree CRDT's, or for a node it has never
    /// placed the flat store's — either only while that parent is alive and can hold
    /// children. A child of a leaf sits at the root, as a child of a deleted node does.
    private func resolvedParent(of nodeID: String, crdt: CRDTDocument) -> String? {
        let candidate: String? = if let entry = crdt.treeMove.parentMap[nodeID] {
            entry
        } else {
            parents[nodeID]
        }
        guard let candidate, !crdt.tombstones.contains(candidate),
              nodes[candidate]?.kind.canHaveChildren == true
        else { return nil }
        return candidate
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
        parent: (String) -> String?
    ) -> [String]? {
        guard nodes[parentID]?.kind.canHaveChildren == true else { return nil }
        let listed = crdt.childrenLists[parentID]?.elements ?? []
        let candidates = ((journal.children[parentID] ?? nil) ?? []) + (children[parentID] ?? []) + listed + arrivals
        let ordered = order(candidates, listed: listed) { parent($0) == parentID }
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

    /// The root order as the CRDT gives it, by the same rule as a children list.
    private func settledRootOrder(
        journal: FlatStoreJournal,
        arrivals: [String],
        crdt: CRDTDocument,
        parent: (String) -> String?
    ) -> [String] {
        let listed = crdt.childrenLists[CRDTDocument.rootListID]?.elements ?? []
        let candidates = (journal.rootOrder ?? []) + firstPageRootIDs + listed + arrivals
        return order(candidates, listed: listed) { parent($0) == nil }
    }

    /// The live candidates a parent holds, in the list's order and then sorted.
    private func order(_ candidates: [String], listed: [String], holds: (String) -> Bool) -> [String] {
        let expected = Set(candidates.filter { nodes[$0] != nil && holds($0) })
        var seen = Set<String>()
        let ordered = listed.filter { expected.contains($0) && seen.insert($0).inserted }
        return ordered + expected.subtracting(seen).sorted()
    }
}
