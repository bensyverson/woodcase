//
//  EditOperation+Pages.swift
//  Woodcase
//

import Foundation

public extension EditOperation {
    /// Parameters for inserting a page, with the nodes it holds.
    ///
    /// ```swift
    /// try document.apply(.insertPage(EditOperation.InsertPage(page: PenPage(id: "k4Qz9", name: "Parts"))))
    /// ```
    struct InsertPage: Friendly {
        /// Creates the parameters.
        ///
        /// - Parameters:
        ///   - page: The page, its children allowed. Its id, and every id on it, must be
        ///     free among the document's pages and nodes.
        ///   - index: Its position among the pages, or `nil` to append.
        public init(page: PenPage, index: Int? = nil) {
            self.page = page
            self.index = index
        }

        /// The page to insert.
        public var page: PenPage

        /// Its position among the pages, or `nil` to append.
        public var index: Int?
    }

    /// Parameters for deleting a page and every node on it.
    ///
    /// The last page cannot be deleted. Instances elsewhere of a component on the page
    /// are weighed over the whole page at once (``EditableDocument/strandedInstances(deletingPage:)``),
    /// under the policy a node delete has (``DeleteNode/Instances``).
    struct DeletePage: Friendly {
        /// Creates the parameters.
        ///
        /// - Parameters:
        ///   - pageID: The page.
        ///   - instances: What to do about instances the delete would strand.
        public init(pageID: String, instances: DeleteNode.Instances = .refuse) {
            self.pageID = pageID
            self.instances = instances
        }

        /// The page to delete.
        public var pageID: String

        /// What to do about component instances this delete would strand.
        public var instances: DeleteNode.Instances

        /// Decodes the parameters, ``instances`` defaulting to refusing.
        ///
        /// - Parameter decoder: The decoder.
        /// - Throws: `DecodingError`.
        public init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            pageID = try container.decode(String.self, forKey: .pageID)
            instances = try container.decodeIfPresent(DeleteNode.Instances.self, forKey: .instances) ?? .refuse
        }

        private enum CodingKeys: String, CodingKey {
            case pageID
            case instances
        }
    }

    /// Parameters for moving a page among the pages.
    struct MovePage: Friendly {
        /// Creates the parameters.
        ///
        /// - Parameters:
        ///   - pageID: The page.
        ///   - index: Its final position.
        public init(pageID: String, index: Int) {
            self.pageID = pageID
            self.index = index
        }

        /// The page to move.
        public var pageID: String

        /// Its final position among the pages.
        public var index: Int
    }

    /// Parameters for replacing a page's header: its name and its extras.
    struct UpdatePage: Friendly {
        /// Creates the parameters.
        ///
        /// - Parameters:
        ///   - pageID: The page.
        ///   - name: Its name; `nil` only to restore a name a file left out.
        ///   - extras: Its unmodeled keys, as they travel with it; nothing authors them.
        public init(pageID: String, name: String?, extras: PenExtras) {
            self.pageID = pageID
            self.name = name
            self.extras = extras
        }

        /// The page to update.
        public var pageID: String

        /// The page's name.
        public var name: String?

        /// The page's unmodeled keys.
        public var extras: PenExtras
    }
}

extension EditOperation {
    /// The page a page operation is about.
    var subjectPageID: String? {
        switch self {
        case let .insertPage(op): op.page.id
        case let .deletePage(op): op.pageID
        case let .movePage(op): op.pageID
        case let .updatePage(op): op.pageID
        default: nil
        }
    }

    /// The operation with the page of a top-level insert or move filled in: the one
    /// "no page" means against this document. A move keeps the node's page; an insert
    /// goes to the first, which a later page move would change, so a recorded operation
    /// names it.
    ///
    /// - Parameter document: The document the operation is about to be applied to.
    /// - Returns: The operation, naming the page wherever the parent is `nil`.
    func namingPage(in document: EditableDocument) -> EditOperation {
        switch self {
        case var .insertNode(op) where op.parentID == nil && op.pageID == nil:
            op.pageID = document.firstPageID
            return .insertNode(op)
        case var .moveNode(op) where op.newParentID == nil && op.pageID == nil:
            op.pageID = document.pageID(containing: op.nodeID)
            return .moveNode(op)
        default:
            return self
        }
    }
}
