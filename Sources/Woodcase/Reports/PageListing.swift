//
//  PageListing.swift
//  Woodcase
//

import Foundation

/// A document's pages in order, with its revision: what `woodcase pages` prints and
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
        public let revision: String?
    }

    /// The pages, first page first.
    public let pages: [Row]

    /// The document revision, which an add of a page quotes back.
    public let revision: String

    /// Lists a document's pages.
    ///
    /// - Parameter document: The document.
    public init(of document: EditableDocument) {
        pages = document.pages.map { page in
            Row(id: page.id, name: page.name, boards: page.rootIDs.count, revision: document.revision(of: page.id))
        }
        revision = document.documentRevision
    }

    /// One row per page, then the revision.
    public var text: String {
        let rows = pages.map { page in
            "\(page.name ?? "(unnamed)")  \(page.id)  \(page.boards) \(page.boards == 1 ? "board" : "boards")"
        }
        return (rows + ["revision \(revision)"]).joined(separator: "\n")
    }
}
