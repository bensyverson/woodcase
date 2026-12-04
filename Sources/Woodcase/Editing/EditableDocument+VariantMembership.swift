//
//  EditableDocument+VariantMembership.swift
//  Woodcase
//

import Foundation

/// Which variants belong to which set, read from the flat store as it stands.
///
/// The same membership ``ComponentVariantSet`` reads from a materialized set (the
/// outermost reusable nodes under it, a nested set keeping its own), for the callers
/// that run in the middle of a mutation, when the memoized index may be stale.
extension EditableDocument {
    /// The set a variant belongs to.
    ///
    /// - Parameter nodeID: The node.
    /// - Returns: The set's id, or `nil` when the node is no set's variant.
    func variantSetID(owning nodeID: String) -> String? {
        guard let node = nodes[nodeID], node.common.marksComponent, !node.isVariantSet else { return nil }
        var current = parents[nodeID]
        var seen: Set<String> = []
        while let id = current, seen.insert(id).inserted, let ancestor = nodes[id] {
            if ancestor.isVariantSet {
                return id
            }
            if ancestor.common.marksComponent {
                return nil
            }
            current = parents[id]
        }
        return nil
    }

    /// A set's variants.
    ///
    /// - Parameter setID: The node.
    /// - Returns: The ids of its variants; empty for anything but a set.
    func variantIDs(ofSet setID: String) -> [String] {
        guard nodes[setID]?.isVariantSet == true else { return [] }
        var found: [String] = []
        var pending = children[setID] ?? []
        var seen: Set<String> = []
        while let id = pending.popLast() {
            guard seen.insert(id).inserted, let node = nodes[id], !node.isVariantSet else { continue }
            if node.common.marksComponent {
                found.append(id)
            } else {
                pending += children[id] ?? []
            }
        }
        return found
    }
}
