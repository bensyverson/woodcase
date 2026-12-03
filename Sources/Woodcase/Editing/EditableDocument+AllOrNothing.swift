//
//  EditableDocument+AllOrNothing.swift
//  Woodcase
//

import Foundation

/// Edits carried out as several primitives — a detach, a detaching delete, a
/// collaborative replace — land whole or not at all.
extension EditableDocument {
    /// Runs an edit made of several primitives, putting the document back as it was if
    /// one of them throws.
    ///
    /// The CRDT goes back with the flat store: its operations were never returned to the
    /// caller, so no peer holds them, and keeping them would leave this replica apart
    /// from every other.
    ///
    /// - Parameter body: The edit.
    /// - Returns: Whatever `body` returns.
    /// - Throws: Whatever `body` throws, the document unchanged.
    func allOrNothing<T>(_ body: () throws -> T) throws -> T {
        let crdtBefore = crdtDocument?.snapshot()
        let before = (nodes: nodes, children: children, parents: parents, pages: pages, registry: componentRegistry)
        do {
            return try body()
        } catch {
            let touched = Array(Set(nodes.keys).union(before.nodes.keys))
            invalidatingCaches(touching: touched) {
                nodes = before.nodes
                children = before.children
                parents = before.parents
                pages = before.pages
                rootPages = Self.rootIndex(of: before.pages)
                _revisionCache?.forgetPages()
                componentRegistry = before.registry
            }
            _layoutCache?.invalidateAll()
            if let crdtBefore {
                crdtDocument?.restore(crdtBefore)
            }
            throw error
        }
    }
}
