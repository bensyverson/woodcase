//
//  PenDocument+Pages.swift
//  Woodcase
//

import Foundation

public extension PenDocument {
    /// The top-level nodes of the first page: what a reader that does not handle pages
    /// yet reads and writes.
    ///
    /// A temporary accessor while pages reach code generation, the viewer, the clipboard,
    /// bundles and the CLI's addressing. Every use of it skips pages two and up; search
    /// for it by name.
    var firstPageChildren: [PenNode] {
        get { pages.first?.children ?? [] }
        set {
            if pages.isEmpty {
                pages = [PenPage(id: PenPage.newID(avoiding: Self.idsTakenFromNewPage(in: newValue)), children: newValue)]
            } else {
                pages[0].children = newValue
            }
        }
    }

    /// The top-level nodes of every page, page by page: for a pass that is about nodes
    /// rather than places, such as finding a component or a font.
    ///
    /// Nodes of different pages share coordinates: nothing may compare the positions of
    /// two of them unless they are on one page.
    var allPageChildren: [PenNode] {
        pages.count == 1 ? pages[0].children : pages.flatMap(\.children)
    }

    /// The id of the page a node is on, at any depth — in an expanded document, an
    /// instance's nodes under their expanded ids included.
    ///
    /// - Parameter nodeID: The node.
    /// - Returns: The page's id, or `nil` when the document holds no such node.
    func pageID(containing nodeID: String) -> String? {
        pages.first { PenLayoutEngine.node(id: nodeID, in: $0.children) != nil }?.id
    }
}

extension PenDocument {
    /// Whether some of these nodes are on different pages, where no one canvas holds them.
    ///
    /// - Parameter nodeIDs: The nodes; one the document does not hold is on no page.
    func spansPages(_ nodeIDs: [String]) -> Bool {
        pages.count > 1 && Set(nodeIDs.compactMap(pageID(containing:))).count > 1
    }

    /// The top-level nodes of one canvas: what anything that compares positions reads.
    ///
    /// - Parameter pageID: The page, or `nil` for the first, as a path that names no
    ///   page means it.
    /// - Returns: The page's nodes, empty for a page the document does not hold.
    func canvasChildren(onPage pageID: String?) -> [PenNode] {
        guard let pageID else { return firstPageChildren }
        return pages.first { $0.id == pageID }?.children ?? []
    }

    /// Every id in a forest, at any depth.
    static func ids(in nodes: [PenNode]) -> Set<String> {
        var result: Set<String> = []
        var pending = nodes
        while let node = pending.popLast() {
            result.insert(node.id)
            pending += node.kind.inlineChildren
        }
        return result
    }

    /// Every id the id of a page made for `nodes` must differ from: the nodes' own, at
    /// any depth, and those of the nodes their `ref`s write into overrides and slots.
    static func idsTakenFromNewPage(in nodes: [PenNode]) -> Set<String> {
        var result: Set<String> = []
        var written: [AnyCodable] = []
        var pending = nodes
        while let node = pending.popLast() {
            result.insert(node.id)
            pending += node.kind.inlineChildren
            guard case let .ref(data) = node.kind else { continue }
            written += (data.descendants ?? [:]).values.map { .dictionary($0.properties) }
            written += data.rootOverrides.map { [.dictionary($0)] } ?? []
        }
        while let value = written.popLast() {
            switch value {
            case let .array(items):
                written += items
            case let .dictionary(object):
                if object["type"] != nil, case let .string(id)? = object["id"] {
                    result.insert(id)
                }
                written += [object["children"]].compactMap(\.self)
                if case let .dictionary(descendants)? = object["descendants"] {
                    written += descendants.values
                }
            default:
                break
            }
        }
        return result
    }

    /// This document with each page's top-level nodes rewritten, the pages themselves
    /// kept.
    ///
    /// - Parameter transform: Rewrites one page's nodes.
    /// - Returns: The rewritten document.
    func mappingPageChildren(_ transform: ([PenNode]) throws -> [PenNode]) rethrows -> PenDocument {
        var result = self
        for index in result.pages.indices {
            result.pages[index].children = try transform(result.pages[index].children)
        }
        return result
    }
}
