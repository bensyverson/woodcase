//
//  DocumentLinter+PenDeletesConnection.swift
//  Woodcase
//

import Foundation

/// The ``LintCheck/penDeletesConnection`` check.
///
/// `connection` is not in the published .pen schema, and Pen's CLI deletes such a node when
/// it saves the file. Woodcase draws and edits it, so nothing is wrong until Pen saves —
/// and then the line is gone, with no way to see that from the file that is left.
extension DocumentLinter {
    /// A connection node.
    ///
    /// - Parameters:
    ///   - row: The row the node renders at, for the finding's id and path.
    ///   - node: The node as it renders.
    /// - Returns: Zero or one finding.
    static func penDeletesConnection(_ row: TreeRow, node: PenNode) -> [LintFinding] {
        guard case .connection = node.kind else { return [] }
        return [finding(
            .penDeletesConnection, row,
            "is a connection, which Pen deletes when it saves the file. It draws in Woodcase; keep Pen "
                + "from saving this file, or draw the line as a path if it must survive."
        )]
    }
}
