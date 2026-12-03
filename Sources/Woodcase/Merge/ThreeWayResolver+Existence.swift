//
//  ThreeWayResolver+Existence.swift
//  Woodcase
//

import Foundation

/// Which nodes the merged document holds (the design's algorithm step 3).
extension ThreeWayResolver {
    /// Resolves the nodes one side deleted or added.
    ///
    /// - A node theirs deleted goes, unless ours edited it or anything under it, or
    ///   added something under it: then it stays, with every ancestor theirs deleted,
    ///   each reported as ``MergeConflict/Kind/editedLocallyDeletedExternally``. Ours
    ///   reordering its children is not enough on its own.
    /// - A node ours deleted stays deleted. When theirs edited it or anything under it,
    ///   the topmost node ours deleted is reported as
    ///   ``MergeConflict/Kind/deletedLocallyEditedExternally``, carrying both subtrees.
    /// - A node only theirs added is inserted, unless its parent or page does not
    ///   survive, or the parent becomes a leaf — ours deleted it or retyped it — then the
    ///   topmost such insert is dropped and reported as
    ///   ``MergeConflict/Kind/orphanedExternalInsert``, carrying its subtree. One whose
    ///   id a page of the merge holds is dropped as ``MergeConflict/Kind/addedTwice``.
    mutating func resolveExistence() {
        removed = Set(theirsChanges.nodes.lazy.filter { $0.value.existence == .removed }.map(\.key))
            .filter { ours.nodes[$0] != nil }

        // A reorder alone does not keep a node theirs deleted: every child that stays
        // under it stays for an edit of its own, which keeps the node anyway.
        let seeds = oursChanges.nodes.filter { id, change in
            change.existence == .added || isEdited(change) && !(change.keys == [.children] && removed.contains(id))
        }.keys
        for id in seeds.sorted() {
            keepChain(from: id, kind: .editedLocallyDeletedExternally)
        }

        reportLocalDeletesOfExternalEdits()
        dropOrphanedInserts()
    }

    /// Keeps `id`, if the merge was removing it, and every ancestor of it in the local
    /// tree the merge was removing, reporting each with `kind`.
    ///
    /// The climb stops at a node theirs moved and ours did not: it goes under theirs'
    /// parent, which theirs holds, so the local ancestors above it keep nothing.
    ///
    /// - Parameters:
    ///   - id: The node to keep.
    ///   - kind: How to report each node kept.
    ///   - oursParent: Whether `id` itself stays under ours' parent even though theirs
    ///     moved it — the merge declined that move.
    mutating func keepChain(from id: String, kind: MergeConflict.Kind, oursParent: Bool = false) {
        var current: String? = id
        while let node = current {
            if removed.remove(node) != nil {
                report(.existence(nodeID: node), kind)
            } else if node != id || !oursParent, takesTheirsParent(node) {
                return
            }
            current = ours.parents[node]
        }
    }

    /// Whether a node both sides hold moved in theirs only, so the merge takes theirs' parent.
    private func takesTheirsParent(_ id: String) -> Bool {
        guard base.nodes[id] != nil, theirs.nodes[id] != nil else { return false }
        let original = slot(of: id, in: base)
        let external = slot(of: id, in: theirs)
        if let page = external.pageID, !takesExternalNodes(page: page) {
            return false
        }
        return external != original && slot(of: id, in: ours) == original
    }

    /// Reports each topmost node ours deleted under which theirs edited something.
    private mutating func reportLocalDeletesOfExternalEdits() {
        var tops: Set<String> = []
        for (id, change) in theirsChanges.nodes where ours.nodes[id] == nil && isEdited(change) {
            var top = id
            while let parent = base.parents[top], ours.nodes[parent] == nil {
                top = parent
            }
            tops.insert(top)
        }
        for top in tops.sorted() {
            report(
                .existence(nodeID: top), .deletedLocallyEditedExternally,
                base: subtree(top, of: base), theirs: theirs.nodes[top].flatMap { _ in subtree(top, of: theirs) }
            )
        }
    }

    /// Drops every external insert whose parent does not survive, reporting the topmost.
    private mutating func dropOrphanedInserts() {
        let inserts = theirsChanges.nodes.filter { $0.value.existence == .added && ours.nodes[$0.key] == nil }.keys
        var fate: [String: Bool] = [:]
        for id in inserts.sorted() {
            guard !isTakenInsert(id, fate: &fate) else { continue }
            dropped.insert(id)
            if excludedNodes.contains(id) {
                report(.existence(nodeID: id), .addedTwice, theirs: subtree(id, of: theirs))
            } else if theirs.parents[id].map({ !inserts.contains($0) }) ?? true {
                report(.existence(nodeID: id), .orphanedExternalInsert, theirs: subtree(id, of: theirs))
            }
        }
    }

    /// Whether an external insert survives: its parent is a page that takes it, a node
    /// the local side holds that stays a container, or another insert that survives —
    /// and no page holds its id.
    private func isTakenInsert(_ id: String, fate: inout [String: Bool]) -> Bool {
        if let known = fate[id] {
            return known
        }
        var chain: [String] = []
        var current = id
        var taken = true
        // Climb the chain of inserts iteratively, then settle every one on it at once.
        while true {
            if let known = fate[current] {
                taken = known
                break
            }
            if excludedNodes.contains(current) {
                taken = false
                break
            }
            chain.append(current)
            guard let parent = theirs.parents[current] else {
                taken = theirs.rootPages[current].map(takesExternalNodes(page:)) ?? false
                break
            }
            if ours.nodes[parent] != nil {
                taken = canHoldChildren(parent)
                break
            }
            guard base.nodes[parent] == nil else {
                taken = false
                break
            }
            current = parent
        }
        for link in chain {
            fate[link] = taken
        }
        fate[id] = taken
        return taken
    }

    /// A node's subtree as the .pen file writes it, for a conflict to carry.
    func subtree(_ id: String, of document: EditableDocument) -> AnyCodable? {
        try? NodePropertyCodec.encode(document.materializeSubtree(rootID: id))
    }

    // MARK: - Components

    /// Keeps every component the merge would remove while a node it keeps still renders
    /// it — with its whole definition and the ancestors theirs deleted — and reports it
    /// as ``MergeConflict/Kind/componentKeptForLocalInstance``.
    mutating func keepComponentsForInstances() {
        while true {
            let doomed = removed.filter { ours.componentRegistry[$0] != nil }
            guard !doomed.isEmpty else { return }
            let needed = doomed.intersection(survivingReferences(into: doomed))
            guard !needed.isEmpty else { return }
            for component in needed.sorted() {
                removed.subtract(ours.descendantIDs(of: component))
                report(.existence(nodeID: component), .componentKeptForLocalInstance)
                keepChain(from: component, kind: .componentKeptForLocalInstance)
            }
        }
    }

    /// The components in `targets` that a node in the merged document refers to.
    private func survivingReferences(into targets: Set<String>) -> Set<String> {
        var found: Set<String> = []
        let inserted = contents.keys.filter { ours.nodes[$0] == nil && survives($0) }
        for id in Array(ours.nodes.keys) + inserted where survives(id) {
            guard case let .ref(data)? = (contents[id] ?? ours.nodes[id])?.kind, targets.contains(data.ref) else { continue }
            found.insert(data.ref)
        }
        return found
    }

    /// Reports a component ours deleted that the external side newly instances: the
    /// instance is taken and dangles, and the conflict carries the component to bring
    /// back.
    mutating func reportInstancesOfLocallyDeletedComponents() {
        var targets: Set<String> = []
        for (id, node) in contents where survives(id) {
            let held = Set(ours.nodes[id]?.renderedComponentIDs ?? [])
            for target in node.renderedComponentIDs
                where !held.contains(target) && base.componentRegistry[target] != nil && ours.nodes[target] == nil
            {
                targets.insert(target)
            }
        }
        for target in targets.sorted() where !conflicts.contains(where: { $0.subject == .existence(nodeID: target) }) {
            report(
                .existence(nodeID: target), .deletedLocallyEditedExternally,
                base: subtree(target, of: base), theirs: theirs.nodes[target].flatMap { _ in subtree(target, of: theirs) }
            )
        }
    }
}
