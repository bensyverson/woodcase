//
//  EditableDocument+VariantContext.swift
//  Woodcase
//

import Foundation

/// Where a variants set sits, read from the flat store as it stands.
///
/// An instance of a variant is placed from its set drawn in place
/// (``VariantPlacement``), so what the instance draws depends on the top-level node
/// the set is nested in — its ancestors' theme and size, and what sits beside the set —
/// as well as on the set itself.
extension EditableDocument {
    /// The top-level node a set is nested in.
    ///
    /// - Parameter setID: The set.
    /// - Returns: The node's id, or `nil` when the set is top-level itself, no set, or
    ///   its spine runs in a circle.
    func variantContextRootID(ofSet setID: String) -> String? {
        guard nodes[setID]?.isVariantSet == true, parents[setID] != nil, let top = topLevelAncestors(of: [setID]).flatMap(\.first), top != setID else { return nil }
        return top
    }

    /// The sets nested in each top-level node.
    ///
    /// - Returns: Top-level node id → the ids of the sets nested in it; empty for a
    ///   document whose sets are all top-level.
    func nestedVariantSetsByContext() -> [String: [String]] {
        var result: [String: [String]] = [:]
        for (id, node) in componentRegistry where node.isVariantSet {
            if let root = variantContextRootID(ofSet: id) {
                result[root, default: []].append(id)
            }
        }
        return result
    }
}
