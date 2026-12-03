//
//  DocumentLinter+Pages.swift
//  Woodcase
//

import Foundation

/// The ``LintCheck/pageKeyStripped``, ``LintCheck/pageNameBlank`` and
/// ``LintCheck/variantRefUnresolved`` checks.
extension DocumentLinter {
    /// The document-level findings about pages: what Pen changes in a page when it saves
    /// the file.
    ///
    /// - Parameters:
    ///   - document: The document.
    ///   - page: The id of the one page to check, or `nil` for all of them.
    /// - Returns: The findings, carrying no node.
    static func pageFindings(in document: EditableDocument, page: String? = nil) -> [LintFinding] {
        var found: [LintFinding] = []
        for header in document.pages.map(\.header) where page == nil || header.id == page {
            if !header.extras.isEmpty {
                found.append(LintFinding(
                    check: .pageKeyStripped, nodeID: nil, path: nil,
                    message: "The page \(pageName(header)) holds \(header.extras.keys.joined(separator: ", ")), "
                        + "which Pen strips when it saves the file."
                ))
            }
            if header.name?.allSatisfy(\.isWhitespace) != false {
                found.append(LintFinding(
                    check: .pageNameBlank, nodeID: nil, path: nil,
                    message: "The page \(header.id) has no name, so Pen names it Page N when it saves the file. "
                        + "Name it with `woodcase pages rename <file> \(header.id) <name>`."
                ))
            }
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
