//
//  MaterializedRootCache.swift
//  Woodcase
//

import Foundation

/// The top-level trees the last ``EditableDocument/materializeSnapshot(overlaying:isolation:)``
/// built, kept so the next snapshot hands back the same values for every top-level node
/// no edit has touched since (leaf `vPzUsY`).
///
/// A node whose kind holds children keeps it in a shared box, and ``PenNode/==(_:_:)``
/// takes two nodes sharing that box as equal without walking the subtree. So a host that
/// compares each top-level node with the one it saw last — as Penumbra's incremental
/// expansion does — pays for the boards an edit reached rather than for every board, and
/// the snapshot itself rebuilds only those.
///
/// ## Staying honest
///
/// A tree is forgotten whenever an edit could have changed it: the document stamps the
/// top-level node above every subject of every mutation, before and after it runs,
/// inside ``EditableDocument/invalidatingCaches(touching:_:)`` — the rule the revision
/// and expansion caches already keep — and forgets everything when a pass rewrites the
/// whole store (``EditableDocument/reconcileWholeDocument(journal:)``).
///
/// A snapshot builds its trees off the owner's isolation, and an edit can land while it
/// does. So each tree a snapshot built is stored only if nothing stamped its top-level
/// node after the snapshot read the store: ``clock`` orders the reads and the stamps.
///
/// Not `Sendable`: it lives on the document and is read and written where the document
/// is. What crosses to the build is a copy of ``trees``.
final class MaterializedRootCache {
    /// The kept trees, by top-level node id.
    private(set) var trees: [String: PenNode] = [:]

    /// When each top-level node was last stamped, on ``clock``.
    private var stamps: [String: Int] = [:]

    /// The time of the last forget-everything: no snapshot read before it may store.
    private var floor = 0

    /// Counts reads and stamps, so a snapshot can tell whether a top-level node was
    /// stamped after it read the store.
    private(set) var clock = 0

    /// Whether a snapshot has ever read through the cache. Until one has, nothing is kept
    /// and no build is in flight, so edits need not stamp anything.
    private(set) var isActive = false

    /// An empty cache.
    init() {}

    /// Marks a read of the store, and returns its time.
    ///
    /// - Parameter rootOrder: The top-level nodes the store holds now; trees kept for
    ///   any other are dropped.
    /// - Returns: The time to hand back to ``store(_:readAt:)``.
    func beginRead(rootOrder: [String]) -> Int {
        isActive = true
        if !trees.isEmpty {
            let live = Set(rootOrder)
            if trees.keys.contains(where: { !live.contains($0) }) {
                trees = trees.filter { live.contains($0.key) }
            }
        }
        clock += 1
        return clock
    }

    /// Forgets the trees of top-level nodes an edit may have changed.
    ///
    /// - Parameter rootIDs: The top-level nodes; ids the cache does not hold are stamped
    ///   all the same, so a build in flight does not store them.
    func forget(_ rootIDs: Set<String>) {
        guard !rootIDs.isEmpty else { return }
        clock += 1
        for id in rootIDs {
            stamps[id] = clock
            trees.removeValue(forKey: id)
        }
    }

    /// Forgets every tree, and keeps every build in flight from storing.
    func forgetAll() {
        clock += 1
        floor = clock
        stamps.removeAll()
        trees.removeAll()
    }

    /// Stores the trees a snapshot built, except those stamped since it read the store.
    ///
    /// - Parameters:
    ///   - built: The trees, by top-level node id.
    ///   - readTime: What ``beginRead(rootOrder:)`` returned for the snapshot.
    func store(_ built: [String: PenNode], readAt readTime: Int) {
        guard readTime > floor else { return }
        for (id, tree) in built where (stamps[id] ?? 0) < readTime {
            trees[id] = tree
        }
    }
}
