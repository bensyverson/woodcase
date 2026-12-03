//
//  EditableDocument+Pages.swift
//  Woodcase
//

import Foundation

public extension EditableDocument {
    /// The page with this id.
    ///
    /// - Parameter id: The page's id.
    /// - Returns: The page, or `nil` if the document has none with that id.
    func page(id: String) -> EditablePage? {
        pages.first { $0.id == id }
    }

    /// The id of the first page, the one a path that names no page means.
    var firstPageID: String {
        pages[0].id
    }

    /// The id of the page a node is on.
    ///
    /// - Parameter nodeID: The node.
    /// - Returns: The page holding the top-level node above it, or `nil` for a node the
    ///   document does not hold.
    func pageID(containing nodeID: String) -> String? {
        guard nodes[nodeID] != nil else { return nil }
        return rootPages[ancestors(of: nodeID).last ?? nodeID]
    }

    /// The top-level nodes of one page, in order.
    ///
    /// - Parameter pageID: The page.
    /// - Returns: The ids, empty for a page the document does not hold.
    func rootIDs(onPage pageID: String) -> [String] {
        page(id: pageID)?.rootIDs ?? []
    }

    /// Every top-level node, page by page.
    ///
    /// An index into this list addresses no page: positions are per page
    /// (``rootIDs(onPage:)``).
    var allRootIDs: [String] {
        pages.flatMap(\.rootIDs)
    }
}

extension EditableDocument {
    /// What to tell a reader of a document with pages it will not see, or `nil` for a
    /// document of one page.
    package var skippedPagesNotice: String? {
        PenDocument(pages: pages.map(\.header)).skippedPagesMessage
    }

    /// The position of a page in ``pages``.
    func pageIndex(of pageID: String) -> Int? {
        pages.firstIndex { $0.id == pageID }
    }

    /// Whether an id names a node or a page: the two share one namespace.
    func isIDInUse(_ id: String) -> Bool {
        nodes[id] != nil || pageIndex(of: id) != nil
    }

    /// Every page id, which no new node may take.
    var pageIDs: Set<String> {
        Set(pages.map(\.id))
    }

    /// The first page's top-level nodes: all of a document of one page, and what a
    /// reader that knows nothing of pages sees.
    var firstPageRootIDs: [String] {
        pages[0].rootIDs
    }

    /// The top-level nodes of a page, the first when none is named.
    ///
    /// - Parameter pageID: The page, or `nil` for the first.
    func rootList(onPage pageID: String?) -> [String] {
        rootIDs(onPage: pageID ?? firstPageID)
    }

    /// Where a top-level node stands: its page and its index there.
    ///
    /// - Parameter nodeID: The node.
    /// - Returns: `nil` for a node that is not top-level.
    func rootPosition(of nodeID: String) -> (pageID: String, index: Int)? {
        guard let pageID = rootPages[nodeID], let index = rootIDs(onPage: pageID).firstIndex(of: nodeID) else {
            return nil
        }
        return (pageID, index)
    }

    /// Writes a node into a page's list of top-level nodes.
    ///
    /// - Parameters:
    ///   - nodeID: The node.
    ///   - pageID: The page, or `nil` for the first.
    ///   - index: Its position, clamped to the list; `nil` appends.
    func addRoot(_ nodeID: String, toPage pageID: String?, at index: Int? = nil) {
        let page = pageID.flatMap(pageIndex(of:)) ?? 0
        let count = pages[page].rootIDs.count
        pages[page].rootIDs.insert(nodeID, at: min(max(index ?? count, 0), count))
        rootPages[nodeID] = pages[page].id
        _revisionCache?.forgetPage(pages[page].id)
    }

    /// Takes a node out of the top-level list it is in, if any.
    ///
    /// - Parameter nodeID: The node.
    func removeRoot(_ nodeID: String) {
        guard let pageID = rootPages.removeValue(forKey: nodeID), let page = pageIndex(of: pageID) else { return }
        pages[page].rootIDs.removeAll { $0 == nodeID }
        _revisionCache?.forgetPage(pageID)
    }

    /// Replaces one page's list of top-level nodes.
    ///
    /// - Parameters:
    ///   - ids: The new list.
    ///   - pageID: The page.
    func setRoots(_ ids: [String], onPage pageID: String) {
        guard let page = pageIndex(of: pageID) else { return }
        for id in pages[page].rootIDs where rootPages[id] == pageID {
            rootPages[id] = nil
        }
        pages[page].rootIDs = ids
        for id in ids {
            rootPages[id] = pageID
        }
        _revisionCache?.forgetPage(pageID)
    }

    /// The page of each top-level node of a list of pages.
    static func rootIndex(of pages: [EditablePage]) -> [String: String] {
        var result: [String: String] = [:]
        for page in pages {
            for id in page.rootIDs {
                result[id] = page.id
            }
        }
        return result
    }
}
