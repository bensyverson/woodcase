//
//  PageListing.swift
//  Woodcase
//

import Foundation

/// A document's pages in order, with its document revision: what `woodcase pages` prints and
/// `doc.pages.list()` answers.
public struct PageListing: Friendly {
    /// One page.
    public struct Row: Friendly {
        /// The page's id.
        public let id: String
        /// Its name, or `nil` for a page a file left unnamed.
        public let name: String?
        /// How many boards it holds: its top-level nodes.
        public let boards: Int
        /// The page's revision, which a page write quotes back to guard the page.
        public let nodeRevision: String?
    }

    /// The pages, first page first.
    public let pages: [Row]

    /// The document revision, which an add of a page quotes back.
    public let documentRevision: String

    /// Lists a document's pages.
    ///
    /// - Parameter document: The document.
    public init(of document: EditableDocument) {
        pages = document.pages.map { page in
            Row(id: page.id, name: page.name, boards: page.rootIDs.count, nodeRevision: document.revision(of: page.id))
        }
        documentRevision = document.documentRevision
    }

    /// The header line (`docrev <revision>  N pages`), then one row per page.
    public var text: String {
        let rows = pages.map { page in
            "\(page.name ?? "(unnamed)")  \(page.id)  \(page.boards) \(page.boards == 1 ? "board" : "boards")"
        }
        return (["docrev \(documentRevision)  \(pages.count) \(pages.count == 1 ? "page" : "pages")"] + rows).joined(separator: "\n")
    }
}
