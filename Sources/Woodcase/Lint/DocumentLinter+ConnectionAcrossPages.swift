//
//  DocumentLinter+ConnectionAcrossPages.swift
//  Woodcase
//

import Foundation

/// The ``LintCheck/connectionAcrossPages`` check.
extension DocumentLinter {
    /// A stored connection with an end on a page other than its own.
    ///
    /// - Parameters:
    ///   - row: The row the node renders at.
    ///   - context: What the check reads.
    /// - Returns: Zero or one finding.
    static func connectionAcrossPages(_ row: TreeRow, in context: Context) -> [LintFinding] {
        let document = context.document
        let foreign = document.foreignEndPageIDs(ofConnector: row.id)
        guard !foreign.isEmpty, let own = document.pageID(containing: row.id) else { return [] }
        func named(_ id: String) -> String {
            "\"\(document.page(id: id)?.name ?? id)\""
        }
        return [finding(
            .connectionAcrossPages, row,
            "is a connection on page \(named(own)) with an end on page \(foreign.map(named).joined(separator: " and ")), "
                + "so it draws nothing. Move it and both its ends to one page, or delete it."
        )]
    }
}
