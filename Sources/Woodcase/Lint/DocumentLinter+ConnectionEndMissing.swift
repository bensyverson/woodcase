//
//  DocumentLinter+ConnectionEndMissing.swift
//  Woodcase
//

import Foundation

/// The ``LintCheck/connectionEndMissing`` check.
///
/// An end names a node when some node has that id — authored, or after expansion, as a
/// node inside an instance is named (`Chip/Label`) — or when it is an instance path, which
/// the expander roots the instance's nodes under (`Chip/<component root id>`). An end on
/// another page names a node; ``LintCheck/connectionAcrossPages`` reports that one.
extension DocumentLinter {
    /// A connection with an end that names no node.
    ///
    /// - Parameters:
    ///   - row: The row the node renders at.
    ///   - node: The node as it renders.
    ///   - context: What the check reads.
    /// - Returns: Zero or one finding, naming every such end.
    static func connectionEndMissing(_ row: TreeRow, node: PenNode, in context: Context) -> [LintFinding] {
        guard case let .connection(data) = node.kind, context.document.nodes[row.id] != nil else { return [] }
        let missing = [("source", data.source.path), ("target", data.target.path)].filter { _, path in
            !names(path, in: context)
        }
        guard !missing.isEmpty else { return [] }
        let ends = missing.map { "\($0) \"\($1)\"" }.joined(separator: " and ")
        let verb = missing.count == 1 ? "names" : "name"
        return [finding(
            .connectionEndMissing, row,
            "is a connection whose \(ends) \(verb) no node, so it draws nothing, and a write keeps only the line "
                + "its file last drew. Point the end at a node's id or an instance path, or delete the connection."
        )]
    }

    /// Whether an endpoint path names a node of the document.
    private static func names(_ path: String, in context: Context) -> Bool {
        if context.settled.nodes[path] != nil || context.document.nodes[path] != nil {
            return true
        }
        let instancePrefix = path + String(NodeAddress.separator)
        return context.settled.nodes.keys.contains { $0.hasPrefix(instancePrefix) }
    }
}
