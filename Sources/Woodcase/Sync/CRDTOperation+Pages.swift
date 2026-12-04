//
//  CRDTOperation+Pages.swift
//  Woodcase
//

import Foundation

/// The payload parameters of page operations.
///
/// A page is a node of the replicated tree and of its lists only: the list
/// ``CRDTDocument/rootListID`` orders page ids, and a page's own list orders its boards,
/// whose tree parent it is. Page order and board moves use the list and tree payloads
/// every node uses; these three create a page, delete one and write its header.
public extension CRDTOperation {
    /// Parameters for creating a page: its header alone. Its boards are created under
    /// it, each by its own ``CreateNode``.
    struct CreatePage: Friendly {
        /// The page's id.
        public var pageID: String

        /// The page's name; `nil` as a file left it out.
        public var name: String?

        /// Keys a file wrote on the page beyond its id, name and children.
        public var extras: PenExtras

        /// Creates the parameters.
        ///
        /// - Parameters:
        ///   - pageID: The page's id.
        ///   - name: Its name.
        ///   - extras: Its unmodeled keys.
        public init(pageID: String, name: String?, extras: PenExtras) {
            self.pageID = pageID
            self.name = name
            self.extras = extras
        }
    }

    /// Parameters for deleting a page. Its boards are deleted by their own
    /// ``DeleteNode`` operations.
    struct DeletePage: Friendly {
        /// The page's id.
        public var pageID: String

        /// Creates the parameters.
        ///
        /// - Parameter pageID: The page's id.
        public init(pageID: String) {
            self.pageID = pageID
        }
    }

    /// One field of a page's header, and the value written to it.
    enum PageHeaderWrite: Friendly {
        /// The page's name.
        case name(String?)
        /// The page's unmodeled keys, whole.
        case extras(PenExtras)
    }

    /// Parameters for writing one field of a page's header.
    struct SetPageProperty: Friendly {
        /// The page's id.
        public var pageID: String

        /// The field and its value.
        public var write: PageHeaderWrite

        /// Creates the parameters.
        ///
        /// - Parameters:
        ///   - pageID: The page's id.
        ///   - write: The field and its value.
        public init(pageID: String, write: PageHeaderWrite) {
            self.pageID = pageID
            self.write = write
        }
    }
}
