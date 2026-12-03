//
//  PenDocument+PageDecoding.swift
//  Woodcase
//

import Foundation

extension CodingUserInfoKey {
    /// A ``PenDiagnosticCollector`` told when a document's root holds nodes outside any
    /// page. Set only where that is a fault in the file: one older than pages is
    /// expected to.
    static let penLooseNodeReport = CodingUserInfoKey(rawValue: "woodcase.penLooseNodeReport")!
}

extension PenDocument {
    /// One key of a root entry: enough to tell a page from a node.
    private enum EntryKeys: String, CodingKey {
        case type
    }

    /// Reads the root `children` array as pages, taking in what is not one.
    ///
    /// A file older than 2.26 holds only nodes: they become one page, as Pen's save puts
    /// them. Nodes written beside pages move to the end of the first page, as Pen moves
    /// them, so none is lost. An empty array still gets a page.
    ///
    /// - Parameters:
    ///   - entries: The root `children` array.
    ///   - report: Told how many nodes were outside a page.
    /// - Returns: The pages, at least one.
    /// - Throws: Whatever decoding a page or a node throws.
    static func decodePages(
        from entries: UnkeyedDecodingContainer,
        reportingTo report: PenDiagnosticCollector?
    ) throws -> [PenPage] {
        var entries = entries
        var pages: [PenPage] = []
        var loose: [PenNode] = []
        while !entries.isAtEnd {
            let entry = try entries.superDecoder()
            let type = try? entry.container(keyedBy: EntryKeys.self).decode(String.self, forKey: .type)
            if type == PenPage.typeName {
                try pages.append(PenPage(from: entry))
            } else {
                try loose.append(PenNode(from: entry))
            }
        }
        if !loose.isEmpty {
            let ids = loose.map(\.id).joined(separator: ", ")
            report?.warn(
                "\(loose.count) node(s) sit outside any page (\(ids)); moved into the first page.",
                stage: .migration
            )
        }
        guard !pages.isEmpty else {
            let taken = idsTakenFromNewPage(in: loose)
            return [PenPage(id: PenPage.newID(avoiding: taken), children: loose)]
        }
        pages[0].children += loose
        return pages
    }
}
