//
//  TouchedNode.swift
//  WoodcaseCommandCore
//

import Foundation
import Woodcase

/// One node a multi-node write made or touched, with the `rev` that guards it next.
///
/// `ungroup`, `scale` and `paste` answer with one of these per node, so the next command
/// can quote each node's `rev` without a read. In text each prints as `rev  <id>  <rev>`;
/// a single-subject write (`set`, `group`) prints the bare `rev  <rev>` instead.
struct TouchedNode: Friendly {
    /// The node's id.
    let id: String

    /// The node's name path, or its id when it has none.
    let path: String

    /// The node's revision after the write.
    let nodeRevision: String

    /// The entries for ids.
    ///
    /// A node inside an instance has no revision of its own: a guard on it pins the
    /// outermost instance that stores its overrides, so the entry carries that
    /// instance's revision, as `set` and `override` report at the same address.
    ///
    /// - Parameters:
    ///   - ids: The node ids, in report order; an id inside an instance is its expanded id.
    ///   - document: The document as the write left it.
    /// - Returns: One entry per id the document still holds, or `nil` when none.
    static func entries(for ids: [String], in document: EditableDocument) -> [TouchedNode]? {
        let nodes = ids.compactMap { id -> TouchedNode? in
            if let revision = document.revision(of: id) {
                return TouchedNode(id: id, path: document.namePath(of: id), nodeRevision: revision)
            }
            guard let resolved = try? document.resolve(id),
                  let revision = document.revision(of: resolved.targetID)
            else { return nil }
            return TouchedNode(id: id, path: document.namePath(of: resolved), nodeRevision: revision)
        }
        return nodes.isEmpty ? nil : nodes
    }

    /// The `rev  <id>  <rev>` lines for a report's nodes.
    ///
    /// - Parameter nodes: The report's entries, if any.
    /// - Returns: One line per node.
    static func lines(_ nodes: [TouchedNode]?) -> [String] {
        (nodes ?? []).map { "rev  \($0.id)  \($0.nodeRevision)" }
    }
}
