//
//  PenLayoutIndex.swift
//  Woodcase
//

import Foundation

/// Where each node of an expanded document sits: its parent, its place among its
/// siblings, its depth and its root, keyed by its post-expansion id.
///
/// The layout engine walks a ``PenDocument`` whose nodes hold their children inline, so
/// finding a node's root or ancestors means a walk from the top. This index answers those
/// in a lookup, and it is what translates a source dirty set into the expanded ids layout
/// must redo: ``expandedIDs(for:)``.
///
/// ## Instance roots
///
/// ``PenRefExpander`` prefixes every id inside an instance with its ref's id, so the
/// nodes of the instance placed by `R5` answer to `R5/…`. An **instance root** of a ref
/// is a node whose id starts `<ref>/` and whose parent's does not — the root of the clone,
/// `R5/Card`. Nested instances share the outer prefix (`b3Panel/panelCard/Card`), so they
/// are not roots of their own outer ref. A `ref` left standing by the expander — its
/// component missing — keeps its own id and is found as itself.
///
/// ## Duplicate ids
///
/// Two nodes under one id (an authored `Inst1/Card1` beside the expansion of `Inst1`)
/// cannot both own an entry, exactly as they cannot both own a rect. The first in
/// pre-order keeps the entry; the children of both are listed under the id, so a
/// translation dirties the union — more than it must, never less.
public struct PenLayoutIndex: Friendly {
    /// One node's place in the expanded tree.
    public struct Entry: Friendly {
        /// The parent's expanded id, `nil` for a top-level node.
        public let parent: String?

        /// The node's index among its parent's children — among its page's top-level
        /// nodes for a top-level one.
        public let index: Int

        /// How many ancestors the node has: `0` at the top level.
        public let depth: Int

        /// The expanded id of the top-level node holding it, its own at the top level.
        public let root: String

        /// An entry.
        ///
        /// - Parameters:
        ///   - parent: The parent's expanded id, `nil` at the top level.
        ///   - index: The index among the parent's children.
        ///   - depth: The number of ancestors.
        ///   - root: The top-level node holding it.
        public init(parent: String?, index: Int, depth: Int, root: String) {
            self.parent = parent
            self.index = index
            self.depth = depth
            self.root = root
        }
    }

    /// One page's top-level nodes.
    public struct Page: Friendly, Identifiable {
        /// The page's id.
        public let id: String

        /// Its top-level nodes' expanded ids, in order.
        public let roots: [String]

        /// A page of the index.
        ///
        /// - Parameters:
        ///   - id: The page's id.
        ///   - roots: Its top-level nodes' expanded ids.
        public init(id: String, roots: [String]) {
            self.id = id
            self.roots = roots
        }
    }

    /// The document's pages, in order.
    public internal(set) var pages: [Page] = []

    /// Every page's top-level nodes' expanded ids, page by page. Positions are per page
    /// (``roots(onPage:)``, ``Entry/index``), and nodes of two pages share coordinates.
    public internal(set) var roots: [String] = []

    /// The page of each top-level node.
    var rootPages: [String: String] = [:]

    /// Every node's entry.
    var entries: [String: Entry] = [:]

    /// Every container's children, in order.
    var childLists: [String: [String]] = [:]

    /// The instance roots of each ref, by the ref's id.
    var instanceRootLists: [String: [String]] = [:]

    /// Whether some id names two nodes, so its entry and child list are shared and only
    /// a full walk can say what they hold.
    var hasDuplicates = false

    /// Indexes an expanded document.
    ///
    /// - Parameter document: A ref-expanded document, as the layout engine reads it.
    public init(_ document: PenDocument) {
        // Pre-order from a work list, not recursion, so a deep tree cannot overflow a
        // Swift task's stack in a debug build (`project/2026-09-26-debug-stack-depth.md`).
        setPages(of: document)
        var pending: [(node: PenNode, entry: Entry)] = document.pages.reversed().flatMap { page in
            page.children.enumerated().reversed().map { index, node in
                (node, Entry(parent: nil, index: index, depth: 0, root: node.id))
            }
        }
        while let (node, entry) = pending.popLast() {
            if let parent = entry.parent {
                childLists[parent, default: []].append(node.id)
            }
            if entries[node.id] == nil {
                entries[node.id] = entry
            } else {
                hasDuplicates = true
            }
            if let ref = Self.instanceRoot(node.id, parent: entry.parent) {
                instanceRootLists[ref, default: []].append(node.id)
            }
            let children = PenLayoutEngine.nodeChildren(node) ?? []
            for (index, child) in children.enumerated().reversed() {
                pending.append((child, Entry(parent: node.id, index: index, depth: entry.depth + 1, root: entry.root)))
            }
        }
    }

    /// Takes the pages and their top-level nodes from a document.
    mutating func setPages(of document: PenDocument) {
        pages = document.pages.map { Page(id: $0.id, roots: $0.children.map(\.id)) }
        roots = pages.flatMap(\.roots)
        rootPages = [:]
        for page in pages {
            for root in page.roots where rootPages[root] == nil {
                rootPages[root] = page.id
            }
        }
    }

    /// Whether the index's pages and their top-level nodes are a document's.
    func holdsPages(of document: PenDocument) -> Bool {
        pages.count == document.pages.count && zip(pages, document.pages).allSatisfy { page, other in
            page.id == other.id && page.roots.count == other.children.count
                && zip(page.roots, other.children).allSatisfy { $0 == $1.id }
        }
    }

    /// One page's top-level nodes.
    ///
    /// - Parameter pageID: The page.
    /// - Returns: Their expanded ids, in order; empty for a page the index does not hold.
    public func roots(onPage pageID: String) -> [String] {
        pages.first { $0.id == pageID }?.roots ?? []
    }

    /// The page a node is on.
    ///
    /// - Parameter id: The node's expanded id.
    /// - Returns: The page's id, or `nil` when the index does not hold the node.
    public func pageID(of id: String) -> String? {
        entries[id].flatMap { rootPages[$0.root] }
    }

    /// The id of the outermost ref an expanded id was cloned under: the part before its
    /// first `/`, or `nil` for an id with none.
    ///
    /// - Parameter id: An expanded id.
    /// - Returns: The ref's id.
    static func instancePrefix(of id: String) -> String? {
        id.firstIndex(of: "/").map { String(id[..<$0]) }
    }

    /// The ref a node is an instance root of — the ref its id is prefixed with, when its
    /// parent's id is not — or `nil` for a node that is no instance root.
    ///
    /// - Parameters:
    ///   - id: The node's expanded id.
    ///   - parent: Its parent's expanded id, `nil` at the top level.
    static func instanceRoot(_ id: String, parent: String?) -> String? {
        guard let ref = instancePrefix(of: id), ref != parent.flatMap(instancePrefix(of:)) else { return nil }
        return ref
    }

    /// The number of nodes indexed.
    public var count: Int {
        entries.count
    }

    /// A node's entry, or `nil` when the document holds no node under the id.
    ///
    /// - Parameter id: The node's expanded id.
    public subscript(_ id: String) -> Entry? {
        entries[id]
    }

    /// A node's children, in order; empty for a leaf or an id the index does not hold.
    ///
    /// - Parameter id: The node's expanded id.
    /// - Returns: The children's expanded ids.
    public func children(of id: String) -> [String] {
        childLists[id] ?? []
    }

    /// A node's ancestors, nearest first.
    ///
    /// - Parameter id: The node's expanded id.
    /// - Returns: Its parent, its parent's parent and so on up to its root; empty for a
    ///   top-level node or an id the index does not hold.
    public func ancestors(of id: String) -> [String] {
        var result: [String] = []
        var current = entries[id]?.parent
        while let parent = current {
            result.append(parent)
            current = entries[parent]?.parent
        }
        return result
    }

    /// A node and every node under it, in pre-order.
    ///
    /// - Parameter id: The node's expanded id.
    /// - Returns: The subtree's expanded ids, empty when the index does not hold the id.
    public func subtree(of id: String) -> [String] {
        guard entries[id] != nil else { return [] }
        var result: [String] = []
        var visited: Set<String> = []
        var pending = [id]
        while let next = pending.popLast() {
            // A duplicated id lists the children of both its nodes; visit each id once.
            guard visited.insert(next).inserted else { continue }
            result.append(next)
            pending.append(contentsOf: children(of: next).reversed())
        }
        return result
    }

    /// The roots of the instances a ref placed.
    ///
    /// - Parameter refID: The `ref` node's id.
    /// - Returns: The expanded ids of its instance roots — usually one — in document order.
    public func instanceRoots(of refID: String) -> [String] {
        instanceRootLists[refID] ?? []
    }
}
