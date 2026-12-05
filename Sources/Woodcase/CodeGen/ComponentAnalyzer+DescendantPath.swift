//
//  ComponentAnalyzer+DescendantPath.swift
//  Woodcase
//

import Foundation

/// The one rule that turns a `codegen.props` path into the descendant it names.
///
/// A `codegen.props` entry is `{"<prop name>": "<path>"}`, and the path is a run of `/`-separated
/// child *names* starting at the component's own children — `"Label"`, `"Row/Title"`.
/// A path may walk through a `ref` into the component it names (`"Buy/Label"`, where `Buy`
/// is an instance of `ActionButton`): the prop then forwards to that component's prop
/// (``PropForward``). ``ComponentAnalyzer`` resolves it as it extracts a component's props, to give each
/// prop its target node; `codegen-prop-path` (`DocumentLinter+CodegenPropPath.swift`)
/// resolves it to ask whether it lands anywhere at all. Both call this, so a path the
/// lint calls good is a path
/// codegen wires, and the two cannot drift apart — the reason it lives here rather than
/// being re-derived on the lint side.
public extension ComponentAnalyzer {
    /// The node a `codegen.props` path names.
    ///
    /// - Parameters:
    ///   - path: The path as written: `/`-separated child names relative to `node`'s own
    ///     children, optionally ending in an `@field` (``PropPath``).
    ///   - node: The component's root, materialized with its children.
    ///   - nested: The document's components, which a segment that names a `ref` is entered
    ///     through; with none, a path stops at the first `ref`.
    /// - Returns: The node the last segment names; `node` itself for an empty path or a
    ///   bare `@field`; `nil` when any segment names no child of the one before it.
    static func resolveDescendantPath(_ path: String, from node: PenNode, entering nested: NestedComponents = .none) -> PenNode? {
        resolvePath(path, from: node, entering: nested).node
    }

    /// The node a `codegen.props` path names, and the field it picks.
    ///
    /// A node whose name is the path whole wins over a trailing `@field`, so a node called
    /// `Odd@fill` stays reachable; the field is `nil` then, and for a path with none.
    static func resolveProp(
        _ path: String, from node: PenNode, entering nested: NestedComponents = .none
    ) -> (node: PenNode?, field: PropPath.Field?) {
        let resolved = resolvePath(path, from: node, entering: nested)
        return (resolved.node, resolved.field)
    }

    /// A node's inline children, empty for a kind that holds none.
    ///
    /// A `ref` holds none: an instance's children come from the component it names, which
    /// ``resolvePath(_:from:entering:)`` enters through ``NestedComponents`` and nothing
    /// else does.
    static func childNodes(of node: PenNode) -> [PenNode] {
        switch node.kind {
        case let .frame(data): data.children ?? []
        case let .group(data): data.children ?? []
        default: []
        }
    }
}

extension ComponentAnalyzer {
    /// What a path resolves to.
    struct ResolvedPath: Friendly {
        /// The node the path names, `nil` when it names none.
        var node: PenNode?

        /// The field the path picks, `nil` for the node's first offer.
        var field: PropPath.Field?

        /// The `ref`s the path walked through, outermost first.
        var crossings: [Crossing] = []

        /// The id path Pen keys an override of the node by: the id of each `ref` crossed, then
        /// the node's own — frames in between do not appear, as Pen keys a descendant by its id
        /// within the component that holds it. Empty when nothing resolved.
        var key: [String] {
            guard let node else { return [] }
            return crossings.map(\.ref.id) + [node.id]
        }

        /// The node as the instances the path walks through draw it: each `ref`'s own override
        /// of it applied, the innermost first and the outermost winning. `nil` when nothing
        /// resolved.
        var drawnNode: PenNode? {
            guard var drawn = node else { return nil }
            let key = key
            for (index, crossing) in crossings.enumerated().reversed() {
                let own = key[(index + 1)...].joined(separator: String(NodeAddress.separator))
                if let override = crossing.data.descendants?[own] {
                    drawn = PenNodePatcher.applyOverride(to: drawn, override: override)
                }
            }
            return drawn
        }
    }

    /// A `ref` a path walked through.
    struct Crossing: Friendly {
        /// The `ref` node, in the tree being walked.
        var ref: PenNode

        /// What it entered.
        var entry: NestedComponents.Entry

        /// The `ref`'s payload.
        var data: PenNode.RefData
    }

    /// Resolves `path` from `node`, through `ref`s where `nested` can enter them.
    static func resolvePath(_ path: String, from node: PenNode, entering nested: NestedComponents) -> ResolvedPath {
        if path.isEmpty {
            return ResolvedPath(node: node)
        }
        if let found = resolveNames(path, from: node, entering: nested) {
            return found
        }
        let parsed = PropPath(path)
        guard let field = parsed.field else { return ResolvedPath() }
        var resolved = parsed.nodePath.isEmpty
            ? ResolvedPath(node: node)
            : resolveNames(parsed.nodePath, from: node, entering: nested) ?? ResolvedPath()
        resolved.field = field
        return resolved
    }

    /// The descendant a run of child names reaches, `nil` for none or an empty run.
    private static func resolveNames(_ path: String, from node: PenNode, entering nested: NestedComponents) -> ResolvedPath? {
        var current: PenNode?
        var crossings: [Crossing] = []
        var searchChildren: [PenNode] = childNodes(of: node)
        for segment in path.split(separator: "/").map(String.init) {
            current = searchChildren.first { $0.common.name == segment }
            guard let found = current else { return nil }
            if case let .ref(data) = found.kind, let entry = nested.entry(for: data) {
                crossings.append(Crossing(ref: found, entry: entry, data: data))
                searchChildren = childNodes(of: entry.root)
            } else {
                searchChildren = childNodes(of: found)
            }
        }
        guard let current else { return nil }
        // A path that ends at a `ref` names the instance, not something inside it.
        if case .ref = current.kind, crossings.last?.ref.id == current.id {
            crossings.removeLast()
        }
        return ResolvedPath(node: current, crossings: crossings)
    }
}
