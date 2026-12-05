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

    /// The entries for ids, skipping any the document holds no revision for (a node
    /// inside an instance has none of its own).
    ///
    /// - Parameters:
    ///   - ids: The node ids, in report order.
    ///   - document: The document as the write left it.
    /// - Returns: One entry per id that has a revision, or `nil` when none does.
    static func entries(for ids: [String], in document: EditableDocument) -> [TouchedNode]? {
        let nodes = ids.compactMap { id -> TouchedNode? in
            guard let revision = document.revision(of: id) else { return nil }
            return TouchedNode(id: id, path: document.namePath(of: id), nodeRevision: revision)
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
