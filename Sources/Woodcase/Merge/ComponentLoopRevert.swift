//
//  ComponentLoopRevert.swift
//  Woodcase
//

import Foundation

/// Undoes one external change to one node, in a copy of the external document, because
/// merged with the local side it would close a component loop — and says what was left
/// out. A rewrite loses only the part of the node that closes the loop; see
/// ``withdrawingContent(local:combined:external:)``. See ``DocumentMerge/keepingComponentLoopsOut(base:ours:theirs:merge:)``.
///
/// Not `Friendly`, on purpose: it holds the live documents of one merge.
struct ComponentLoopRevert {
    /// The node whose external change may be the one to leave out.
    let id: String

    /// The edge of the merged graph that closes the loop: the component it leaves and
    /// the one it reaches.
    let edge: (source: String, target: String)

    /// The local document with the merge's operations replayed on it.
    let merged: EditableDocument

    /// The common ancestor.
    let base: EditableDocument

    /// The local side.
    let ours: EditableDocument

    /// The external side, as the merge last read it.
    let theirs: EditableDocument

    /// The external document without the node's change, and the conflicts reporting it;
    /// `nil` when the merge holds the node as the local side does, or the change is not
    /// the external side's.
    func run() -> (EditableDocument, [MergeConflict])? {
        guard merged.nodes[id] != nil, let external = theirs.nodes[id] else { return nil }
        if ours.nodes[id] == nil {
            return removingInsert()
        }
        if merged.parents[id] != ours.parents[id], theirs.parents[id] == merged.parents[id] {
            return restoringParent().map { ($0.0, [$0.1]) }
        }
        guard let local = ours.nodes[id], let combined = merged.nodes[id], combined != local else { return nil }
        return withdrawingContent(local: local, combined: combined, external: external)
    }

    /// Drops a node the external side inserted, with the subtree it wrote under it. A
    /// node the base or the local side already holds, which the external side moved in,
    /// is no part of the insert: it goes back where it was, or to its page's top level
    /// when that place is gone, and is reported as a move left out.
    private func removingInsert() -> (EditableDocument, [MergeConflict])? {
        let copy = EditableDocument(from: theirs.materialize())
        let subtree = try? NodePropertyCodec.encode(theirs.materializeSubtree(rootID: id))
        var conflicts = [MergeConflict(subject: .existence(nodeID: id), kind: .wouldCloseComponentLoop, theirs: subtree)]
        // Outermost first, so a node moved back takes along what is still under it. A
        // node whose old parent is itself still waiting to leave goes after that parent.
        while true {
            let inside = Set(copy.descendantIDs(of: id))
            let waiting = copy.descendantIDs(of: id).dropFirst().filter { base.nodes[$0] != nil || ours.nodes[$0] != nil }
            let ready = waiting.first { originalParent(of: $0).map { !inside.contains($0) } ?? true }
            guard let moved = ready ?? waiting.first else { break }
            var home = originalParent(of: moved)
            if let parent = home, copy.nodes[parent] == nil || inside.contains(parent) {
                home = nil
            }
            conflicts.append(moving(moved, under: home, in: copy))
        }
        let doomed = copy.descendantIDs(of: id)
        if let parent = copy.parents[id] {
            copy.children[parent]?.removeAll { $0 == id }
        } else {
            copy.removeRoot(id)
        }
        for node in doomed {
            copy.nodes[node] = nil
            copy.parents[node] = nil
            copy.children[node] = nil
            copy.updateComponentRegistry(for: node)
        }
        return (copy, conflicts)
    }

    /// Puts a node the external side moved back under the parent the base gave it.
    private func restoringParent() -> (EditableDocument, MergeConflict)? {
        let copy = EditableDocument(from: theirs.materialize())
        let original = originalParent(of: id)
        if let original, copy.nodes[original] == nil {
            return nil
        }
        let conflict = moving(id, under: original, in: copy)
        return (copy, conflict)
    }

    /// The parent the base gave a node, or the local side for one the base lacks;
    /// `nil` for a top-level node.
    private func originalParent(of node: String) -> String? {
        base.nodes[node] != nil ? base.parents[node] : ours.parents[node]
    }

    /// Moves a node of an external copy under `parent`, or to the top level of the page
    /// it was on, and reports the external placement left out.
    private func moving(_ node: String, under parent: String?, in copy: EditableDocument) -> MergeConflict {
        if let current = copy.parents[node] {
            copy.children[current]?.removeAll { $0 == node }
        } else {
            copy.removeRoot(node)
        }
        if let parent {
            copy.children[parent, default: []].append(node)
            copy.parents[node] = parent
        } else {
            let page = base.nodes[node] != nil ? base.rootPages[node] : ours.rootPages[node]
            // The external side may have dropped that page along with the move.
            if let page, !copy.isIDInUse(page) {
                restorePage(page, in: copy)
            }
            copy.addRoot(node, toPage: page)
            copy.parents[node] = nil
        }
        return MergeConflict(
            subject: .parent(nodeID: node), kind: .wouldCloseComponentLoop,
            base: base.nodes[node].map { _ in Self.parentValue(of: node, in: base) },
            ours: ours.nodes[node].map { _ in Self.parentValue(of: node, in: ours) },
            theirs: Self.parentValue(of: node, in: theirs)
        )
    }

    /// Puts a page the external side dropped back into its copy, empty: the header the
    /// base gave it, after the nearest page before it there that the copy still holds.
    /// A bare page would merge as the external side unnaming and reordering it.
    private func restorePage(_ pageID: String, in copy: EditableDocument) {
        let source = base.page(id: pageID) != nil ? base : ours
        guard let index = source.pageIndex(of: pageID) else { return }
        var page = source.pages[index]
        page.rootIDs = []
        let before = source.pages[..<index].reversed().lazy.compactMap { copy.pageIndex(of: $0.id) }.first
        copy.pages.insert(page, at: before.map { $0 + 1 } ?? 0)
    }

    /// Where a node sits as a conflict carries it: its parent's id, or its page's.
    private static func parentValue(of id: String, in document: EditableDocument) -> AnyCodable {
        (document.parents[id] ?? document.rootPages[id]).map(AnyCodable.string) ?? .null
    }
}
