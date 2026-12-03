//
//  EditableDocument+SnapshotReuse.swift
//  Woodcase
//

import Foundation

/// How ``EditableDocument/materializeSnapshot(overlaying:isolation:)`` shares the trees of
/// untouched top-level nodes with the snapshot before (``MaterializedRootCache``).
///
/// A snapshot is taken in three steps, so the tree walk can leave the owner's isolation:
/// ``beginSnapshot(overlaying:)`` reads the store and the kept trees where the document
/// lives, ``SnapshotPlan/build()`` builds what is missing anywhere, and
/// ``finishSnapshot(_:)`` keeps what it built, back where the document lives.
extension EditableDocument {
    /// What a snapshot read from the store: the flat store, the trees it may reuse, and
    /// which top-level nodes it must build afresh.
    struct SnapshotPlan {
        /// The flat store as read, without the overlay.
        let snapshot: FlatStoreSnapshot

        /// Stored nodes to draw in place of the store's.
        let overlay: [String: PenNode]

        /// The top-level nodes an overlaid node sits in: built with the overlay, and never
        /// kept.
        let overlaidRoots: Set<String>

        /// The kept trees, by top-level node id.
        let reused: [String: PenNode]

        /// When the store was read (``MaterializedRootCache/beginRead(rootIDs:)``).
        let readTime: Int

        /// Builds the document: each top-level node's kept tree where there is one, a tree
        /// built from the store where there is not.
        ///
        /// - Returns: The document, and the trees built that may be kept.
        nonisolated func build() -> (document: PenDocument, built: [String: PenNode]) {
            let source = overlay.isEmpty ? snapshot : snapshot.overlaying(overlay)
            var built: [String: PenNode] = [:]
            let pages = source.pages.map { page in
                var result = page.header
                result.children.reserveCapacity(page.rootIDs.count)
                for id in page.rootIDs {
                    if let tree = reused[id] {
                        result.children.append(tree)
                        continue
                    }
                    guard let tree = EditableDocument.materializeNodes([id], from: source).first else { continue }
                    result.children.append(tree)
                    if !overlaidRoots.contains(id) {
                        built[id] = tree
                    }
                }
                return result
            }
            let document = PenDocument(
                version: source.version,
                themes: source.themes,
                imports: source.imports,
                variables: source.variables,
                fileToken: source.fileToken,
                fonts: source.fonts,
                pages: pages,
                extras: source.extras
            )
            return (document, built)
        }
    }

    /// Reads the store for a snapshot, with the trees it may reuse.
    ///
    /// - Parameter overlay: Stored nodes to draw in place of the store's
    ///   (``materializeSnapshot(overlaying:isolation:)``).
    /// - Returns: The plan to build.
    func beginSnapshot(overlaying overlay: [String: PenNode] = [:]) -> SnapshotPlan {
        let snapshot = FlatStoreSnapshot(
            nodes: nodes, children: children, pages: pages,
            version: version, themes: themes, imports: imports, variables: variables,
            fileToken: fileToken, fonts: fonts, extras: extras
        )
        let cache = _materializedRoots
        let roots = allRootIDs
        let readTime = cache.beginRead(rootIDs: roots)
        // With no top to name, an overlaid node could sit anywhere: reuse nothing.
        let overlaid = topLevelAncestors(of: overlay.keys.filter { nodes[$0] != nil }) ?? Set(roots)
        var reused = cache.trees
        for id in overlaid {
            reused.removeValue(forKey: id)
        }
        return SnapshotPlan(snapshot: snapshot, overlay: overlay, overlaidRoots: overlaid, reused: reused, readTime: readTime)
    }

    /// Keeps the trees a snapshot built, for the next one to share.
    ///
    /// - Parameters:
    ///   - plan: The plan the snapshot built.
    ///   - built: The trees ``SnapshotPlan/build()`` returned as keepable.
    func finishSnapshot(_ plan: SnapshotPlan, built: [String: PenNode]) {
        _materializedRoots.store(built, readAt: plan.readTime)
    }

    /// The top-level node above each of some nodes, by the parent links: the last node
    /// of each one's spine, itself when it has no parent.
    ///
    /// - Parameter nodeIDs: The nodes; one the store does not hold is its own top.
    /// - Returns: Their top-level ancestors, or `nil` when a spine runs in a circle — a
    ///   parent map a remote batch left cyclic for a moment — and has no top.
    func topLevelAncestors(of nodeIDs: some Sequence<String>) -> Set<String>? {
        var tops: Set<String> = []
        // Which walk reached each node: meeting a node of an earlier walk ends this one
        // where that one ended; meeting one of this walk is a circle.
        var walkOf: [String: Int] = [:]
        for (walk, start) in nodeIDs.enumerated() {
            var current = start
            while true {
                if let earlier = walkOf[current] {
                    guard earlier != walk else { return nil }
                    break
                }
                walkOf[current] = walk
                guard let parent = parents[current] else {
                    tops.insert(current)
                    break
                }
                current = parent
            }
        }
        return tops
    }
}
