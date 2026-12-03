//
//  EditableDocument+PageAddress.swift
//  Woodcase
//

import Foundation

public extension EditableDocument {
    /// The page a page argument names: its id, plain or behind the `#` marker, or its name.
    ///
    /// - Parameter written: The argument as written.
    /// - Returns: The page's id.
    /// - Throws: ``EditingError/pageNotNamed(address:pages:)`` when no page answers, and
    ///   ``EditingError/ambiguousPage(address:candidates:)`` when several share the name.
    func resolvePage(_ written: String) throws -> String {
        let found = pageMatches(written)
        guard let first = found.first else {
            throw EditingError.pageNotNamed(address: written, pages: pageCandidates(pages))
        }
        guard found.count == 1 else {
            throw EditingError.ambiguousPage(address: written, candidates: pageCandidates(found))
        }
        return first.id
    }
}

extension EditableDocument {
    /// The pages a path segment names: the one with that id, which beats any name, or else
    /// every page of that name. A forced segment (`#pgTwo`) matches by id alone.
    func pageMatches(_ segment: String) -> [EditablePage] {
        if let page = pages.first(where: { isPageID(segment, of: $0) }) {
            return [page]
        }
        return NodeAddress.forcedID(in: segment) == nil ? pages.filter { $0.name == segment } : []
    }

    /// Whether a segment is a page's id, plain or forced.
    func isPageID(_ segment: String, of page: EditablePage) -> Bool {
        (NodeAddress.forcedID(in: segment) ?? segment) == page.id
    }

    /// The first segment of the paths on one page: its name where that name leads back to
    /// this page alone, otherwise its id marker.
    ///
    /// - Parameter pageID: The page.
    func pageSegment(for pageID: String) -> String {
        pagePathSegments()[pageID] ?? NodeAddress.marker(forID: pageID)
    }

    /// ``pageSegment(for:)`` for every page at once, read from the document once and kept
    /// until an edit changes a node or a page: a listing or a lint names thousands of
    /// nodes, and each reading looks through every node.
    ///
    /// - Returns: Page id → its segment.
    func pagePathSegments() -> [String: String] {
        if let known = _pageSegments {
            return known
        }
        let found = readPagePathSegments()
        _pageSegments = found
        return found
    }

    /// Works out every page's segment, looking through the first page's names once.
    private func readPagePathSegments() -> [String: String] {
        let wanted = pages
        let names = Set(wanted.compactMap(\.name))
        // A page's name a first-page node also has would be ambiguous.
        let claimed = Set(nodes.compactMap { id, node -> String? in
            guard let name = node.common.name, names.contains(name), pageID(containing: id) == firstPageID else {
                return nil
            }
            return name
        })
        return Dictionary(wanted.map { page in
            guard let name = page.name, !name.allSatisfy(\.isWhitespace), isUsableAsSegment(name),
                  !claimed.contains(name), nodes[name] == nil,
                  pages.allSatisfy({ $0.id == page.id || ($0.name != name && $0.id != name) })
            else { return (page.id, NodeAddress.marker(forID: page.id)) }
            return (page.id, name)
        }, uniquingKeysWith: { first, _ in first })
    }

    /// Pages as candidates of a page argument.
    private func pageCandidates(_ pages: [EditablePage]) -> [NodeAddressCandidate] {
        pages.map { NodeAddressCandidate(id: $0.id, path: $0.name ?? NodeAddress.marker(forID: $0.id)) }
    }
}
