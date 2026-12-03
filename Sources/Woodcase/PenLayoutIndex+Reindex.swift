//
//  PenLayoutIndex+Reindex.swift
//  Woodcase
//

import Foundation

extension PenLayoutIndex {
    /// Brings the index up to date with an edited document by indexing again only some of
    /// its top-level nodes (leaf `ZbYmcX`).
    ///
    /// The named top-level nodes, and every top-level node the document gained, are
    /// indexed afresh; every one it lost is dropped; every other keeps its entries, its
    /// own entry moved to its new place among the top-level nodes. The result is the
    /// index ``init(_:)`` builds of `document` — provided every top-level node not
    /// named holds the tree it held, which is the caller's to know: ``PenLayoutState``
    /// names every top-level node its invalidation reaches, before the edit and after.
    ///
    /// Where keeping entries could make the result differ from a fresh index, the call
    /// declines and changes nothing: when the index or the document holds an id twice,
    /// or a ref's instance roots would span kept and re-indexed top-level nodes, whose
    /// document order only a full walk knows.
    ///
    /// - Parameters:
    ///   - document: The edited, expanded document.
    ///   - changedRoots: The top-level nodes, by expanded id, whose trees may differ.
    /// - Returns: How many nodes were indexed, or `nil` when the index must be built
    ///   afresh instead.
    mutating func reindex(_ document: PenDocument, roots changedRoots: Set<String>) -> Int? {
        guard !hasDuplicates else { return nil }
        let newRoots = document.allPageChildren.map(\.id)
        let newRootSet = Set(newRoots)
        guard newRootSet.count == newRoots.count else { return nil }
        let oldRootSet = Set(roots)
        var updated = self

        // Drop every node of a top-level node lost or named, before indexing any, so a
        // node that moved between two of them is not taken for a duplicate.
        for root in roots where changedRoots.contains(root) || !newRootSet.contains(root) {
            guard updated.drop(subtreeOf: root) else { return nil }
        }
        updated.setPages(of: document)
        var indexed = 0
        for (position, node) in document.pages.flatMap({ $0.children.enumerated() }) {
            if changedRoots.contains(node.id) || !oldRootSet.contains(node.id) {
                guard let count = updated.add(node, at: position) else { return nil }
                indexed += count
            } else if let entry = updated.entries[node.id], entry.index != position {
                updated.entries[node.id] = Entry(parent: nil, index: position, depth: 0, root: node.id)
            }
        }
        self = updated
        return indexed
    }

    /// Removes a top-level node and everything under it.
    ///
    /// - Parameter root: The top-level node's expanded id.
    /// - Returns: `false` when a ref's instance roots also lie outside it.
    private mutating func drop(subtreeOf root: String) -> Bool {
        for id in subtree(of: root) {
            guard let entry = entries.removeValue(forKey: id) else { continue }
            childLists.removeValue(forKey: id)
            guard let ref = Self.instanceRoot(id, parent: entry.parent), var list = instanceRootLists[ref] else { continue }
            list.removeAll { $0 == id }
            // A list left holding other top-level nodes' instances keeps their order, but
            // whether the re-indexed ones come before or after them is a full walk's to say.
            guard list.isEmpty else { return false }
            instanceRootLists.removeValue(forKey: ref)
        }
        return true
    }

    /// Indexes a top-level node and everything under it, as ``init(_:)`` does.
    ///
    /// - Parameters:
    ///   - root: The top-level node.
    ///   - position: Its index among the top-level nodes.
    /// - Returns: How many nodes were indexed, or `nil` when one of them is already
    ///   indexed, or a ref's instances already have roots elsewhere.
    private mutating func add(_ root: PenNode, at position: Int) -> Int? {
        var pending: [(node: PenNode, entry: Entry)] = [(root, Entry(parent: nil, index: position, depth: 0, root: root.id))]
        var refsStarted: Set<String> = []
        var count = 0
        while let (node, entry) = pending.popLast() {
            guard entries[node.id] == nil else { return nil }
            entries[node.id] = entry
            count += 1
            if let parent = entry.parent {
                childLists[parent, default: []].append(node.id)
            }
            if let ref = Self.instanceRoot(node.id, parent: entry.parent) {
                if refsStarted.insert(ref).inserted, instanceRootLists[ref] != nil {
                    return nil
                }
                instanceRootLists[ref, default: []].append(node.id)
            }
            let children = PenLayoutEngine.nodeChildren(node) ?? []
            for (index, child) in children.enumerated().reversed() {
                pending.append((child, Entry(parent: node.id, index: index, depth: entry.depth + 1, root: entry.root)))
            }
        }
        return count
    }
}
