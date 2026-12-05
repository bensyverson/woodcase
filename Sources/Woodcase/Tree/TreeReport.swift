//
//  TreeReport.swift
//  Woodcase
//

import Foundation

/// The `--json` shape of a settled tree read: the rows, and the document revision
/// they were read at.
///
/// The report's own revision is ``EditableDocument/documentRevision`` — the whole
/// file, which churns under any writer. The pin a caller usually wants is narrower and
/// rides on the rows: every ``TreeRow/rev`` is that node's
/// ``EditableDocument/revision(of:)``, covering its whole subtree. A caller that
/// reasons about one frame and then writes passes that frame's `rev` back — see
/// ``EditableDocument/apply(_:expecting:)`` — so a subtree that changed underneath
/// fails loudly instead of silently applying to a different tree, while an edit
/// somewhere else in the file does not get in the way.
///
/// This is the one struct both the producer (``TreeFormatter/json(_:documentRevision:pages:)``) and
/// any consumer decode, so the wire shape cannot drift.
public struct TreeReport: Friendly {
    /// The document revision the rows were read at.
    public let documentRevision: String

    /// The rows, in pre-order.
    public let rows: [TreeRow]

    /// The pages a whole-document read of several pages covers, in order, empty ones
    /// included; `nil` for a document of one page and for a read of one subtree.
    public let pages: [Page]?

    /// One page of a listing.
    public struct Page: Friendly {
        /// The page's id.
        public let id: String

        /// The page's name; `nil` for a page the file leaves unnamed.
        public let name: String?

        /// Creates a page heading.
        public init(id: String, name: String?) {
            self.id = id
            self.name = name
        }
    }

    /// Creates a report.
    ///
    /// - Parameters:
    ///   - documentRevision: The document revision the rows were read at.
    ///   - rows: The rows, in pre-order.
    ///   - pages: The pages the read covers, or `nil` for one page.
    public init(documentRevision: String, rows: [TreeRow], pages: [Page]? = nil) {
        self.documentRevision = documentRevision
        self.rows = rows
        self.pages = pages
    }
}
