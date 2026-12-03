//
//  DocumentLinter+Pages.swift
//  Woodcase
//

import Foundation

/// The ``LintCheck/pageKeyStripped``, ``LintCheck/pagesSkipped`` and
/// ``LintCheck/variantRefUnresolved`` checks.
extension DocumentLinter {
    /// The document-level findings about pages: one for the pages a lint does not reach,
    /// and one per page holding keys Pen strips.
    ///
    /// - Parameter document: The document.
    /// - Returns: The findings, carrying no node.
    static func pageFindings(in document: EditableDocument) -> [LintFinding] {
        let pages = [document.carried.first] + document.carried.others
        var found: [LintFinding] = []
        if pages.count > 1 {
            let skipped = pages.dropFirst().map(pageName).joined(separator: ", ")
            found.append(LintFinding(
                check: .pagesSkipped, nodeID: nil, path: nil,
                message: "This document has \(pages.count) pages; only the first, \(pageName(pages[0])), was linted. "
                    + "Not linted: \(skipped)."
            ))
        }
        for page in pages where !page.extras.isEmpty {
            found.append(LintFinding(
                check: .pageKeyStripped, nodeID: nil, path: nil,
                message: "The page \(pageName(page)) holds \(page.extras.keys.joined(separator: ", ")), "
                    + "which Pen strips when it saves the file."
            ))
        }
        return found
    }

    /// A `ref` naming a variants set.
    static func variantRefUnresolved(_ row: TreeRow, node: PenNode, in context: Context) -> [LintFinding] {
        guard case let .ref(data) = node.kind, context.document.isVariantSet(data.ref) else { return [] }
        return [finding(.variantRefUnresolved, row, PenDocument.unresolvedVariantMessage(set: data.ref))]
    }

    private static func pageName(_ page: PenPage) -> String {
        "\"\(page.name ?? page.id)\""
    }
}
