//
//  PenRefExpander.swift
//  Woodcase
//
//  Created by Claude on 2026-03-22.
//

import Foundation

/// Stateless ref expander for .pen documents.
///
/// Builds a component registry from components, variants and variants sets, expands `ref`
/// nodes by cloning their target component and applying descendant overrides, then
/// strips the definitions from the output unless the caller is expanding
/// ``PenRefExpander/Purpose/canvas`` output.
///
/// The expander is pure: it returns a new ``PenDocument`` without mutating the input.
///
/// ```swift
/// let expanded = PenRefExpander.expand(document)
/// let canvas = PenRefExpander.expand(document, for: .canvas)
/// ```
public enum PenRefExpander {
    /// What the expansion's output is for, which decides whether reusable component
    /// definitions survive in the returned tree.
    ///
    /// A definition (`reusable: true`) is a root on the canvas like any other: a design
    /// tool draws it wherever it sits in visible flow, and an agent editing the file has
    /// to be able to see the thing it is editing. Code generation and export have no use
    /// for the template once every instance is a concrete clone, so they strip it.
    public enum Purpose: Friendly {
        /// Design-canvas reading and rendering — `shot`, `tree`, `render`, the viewer.
        /// A definition keeps its place in the tree and gets a rect like any artboard.
        case canvas

        /// Code generation or export. Definitions are stripped: only their instances
        /// (`ref` expansions) belong in generated output.
        case export
    }

    // MARK: - Public API

    /// Expands all ref nodes in the document.
    ///
    /// A variants set is measured in the document's declared fonts, registered with no
    /// source file (`relativeTo: nil`): a relative font path is skipped and only an
    /// absolute or URL path registers. A caller with a file expands through
    /// ``EditableDocument``, which resolves relative paths against it.
    ///
    /// - Parameters:
    ///   - document: The parsed .pen document (typically after variable resolution).
    ///   - purpose: What the output is for. Defaults to ``Purpose/export``, which
    ///     strips reusable definitions from the result.
    ///   - imported: Components the document's imports define, keyed by prefixed id —
    ///     ``PenImportedDefinitions/registry``. They join the registry and never the
    ///     tree: an instance of one expands, and the definition itself is no root. The
    ///     document's own component wins on an id both hold.
    ///   - theme: Theme axes pinned over the default, under which a variants set is laid
    ///     out to place an instance that writes no `x` or `y`.
    /// - Returns: A new document with ref nodes replaced by expanded component trees.
    public static func expand(
        _ document: PenDocument,
        for purpose: Purpose = .export,
        imported: [String: PenNode] = [:],
        theme: [String: String] = [:]
    ) -> PenDocument {
        expand(document, for: purpose, imported: imported, theme: theme) {
            GoogleFontResolver.registerLocalDeclaredFonts(of: $0, relativeTo: nil)
        }
    }

    /// ``expand(_:for:imported:theme:)``, registering fonts before a variants set is
    /// measured.
    ///
    /// - Parameters:
    ///   - document: The document.
    ///   - purpose: What the output is for.
    ///   - imported: The components the document's imports define.
    ///   - theme: Theme axes pinned over the default.
    ///   - prepareFonts: Registers the fonts a resolved set names.
    /// - Returns: The expanded document.
    static func expand(
        _ document: PenDocument,
        for purpose: Purpose,
        imported: [String: PenNode],
        theme: [String: String],
        preparingFonts prepareFonts: @escaping (PenDocument) -> Void
    ) -> PenDocument {
        let registry = buildRegistry(from: document.allPageChildren).merging(imported) { own, _ in own }
        let tables = VariantPlacement.Tables(
            variables: document.variables, themes: document.themes, theme: theme, fonts: document.fonts
        )
        let roots = document.allPageChildren
        let contexts = LazyContexts { VariantPlacement.contexts(in: roots) }
        let cache = ResolverCache(
            loops: ComponentLoopIndex(registry: registry),
            placement: VariantPlacement(
                tables: tables, prepareFonts: prepareFonts, contexts: { contexts.value[$0] }
            )
        )
        return document.mappingPageChildren {
            expandNodes($0, registry: registry, visited: [], cache: cache, strippingDefinitions: purpose == .export)
        }
    }

    /// A value found on first use, for a placement that may never need it.
    private final class LazyContexts {
        private let make: () -> [String: PenNode]
        private var found: [String: PenNode]?

        init(_ make: @escaping () -> [String: PenNode]) {
            self.make = make
        }

        var value: [String: PenNode] {
            if let found {
                return found
            }
            let made = make()
            found = made
            return made
        }
    }

    /// Expands every ref in a single node's subtree, including the node itself.
    ///
    /// The subtree entry point: the caller supplies the registry, because a subtree
    /// pulled out of a document cannot see the components living elsewhere in it.
    ///
    /// - Parameters:
    ///   - node: The subtree to expand.
    ///   - registry: Component ID → component, as ``buildRegistry(from:)`` builds it.
    ///   - loops: The registry's component loops, when the caller holds them already —
    ///     a caller expanding many subtrees against one registry finds them once.
    ///   - placement: Places instances of variants sets that write no position; `nil`
    ///     leaves them what they and their variant write.
    /// - Returns: The subtree with its ref nodes replaced by expanded component trees.
    static func expand(
        _ node: PenNode,
        registry: [String: PenNode],
        loops: ComponentLoopIndex? = nil,
        placement: VariantPlacement? = nil
    ) -> PenNode {
        let cache = ResolverCache(loops: loops ?? ComponentLoopIndex(registry: registry), placement: placement)
        return expandNodes([node], registry: registry, visited: [], cache: cache).first ?? node
    }

    // MARK: - Component Registry

    /// Indexes every node a `ref` can name (``PenNode/isComponentDefinition``) by id.
    ///
    /// On a repeated id the first in document order wins — the node Pen keeps the id
    /// for, since it renames every later one on load.
    static func buildRegistry(from nodes: [PenNode]) -> [String: PenNode] {
        var registry: [String: PenNode] = [:]
        var pending = Array(nodes.reversed())
        while let node = pending.popLast() {
            if node.isComponentDefinition, registry[node.id] == nil {
                registry[node.id] = node
            }
            pending.append(contentsOf: node.kind.inlineChildren.reversed())
        }
        return registry
    }

    // MARK: - Ref Expansion

    /// Walks the node array, expanding every ref node, however deep.
    ///
    /// The walk is ``PenTreeRewrite``'s, so it does not recurse: an instance's clone is
    /// prepared when the walk reaches its `ref`, then walked in turn like any subtree.
    ///
    /// A definition the walk keeps is on the chain for everything under it, as the
    /// component is inside an instance of it: a loop's nesting is ignored in the
    /// definition just as in its instances (``ComponentLoop``).
    ///
    /// With `strippingDefinitions`, a reusable definition is left out as the walk
    /// reaches it — in the same pass, so no expanded tree is built only to be thrown
    /// away, which in a debug build costs stack as deep as the tree to free.
    ///
    /// With `expandingOnly`, a `ref` naming any other component is kept as written —
    /// its overrides, handed down by the instance around it, stay its own.
    private static func expandNodes(
        _ nodes: [PenNode],
        registry: [String: PenNode],
        visited: Set<String>,
        cache: ResolverCache,
        strippingDefinitions: Bool = false,
        expandingOnly components: Set<String>? = nil
    ) -> [PenNode] {
        PenTreeRewrite.rewrite(nodes, context: visited) { node, visited in
            if strippingDefinitions, node.isComponentDefinition {
                return .drop
            }
            guard case let .ref(refData) = node.kind else {
                // A definition drawn where it is written is its component, entered: what
                // it holds stops where an instance of it would.
                guard node.isComponentDefinition else { return .descend(node, visited) }
                return .descend(node, visited.union([cache.loops.variants.vertex(of: node.id)]))
            }
            if let components, !components.contains(refData.ref) {
                return .keep(node)
            }
            guard let instance = prepareInstance(
                refNode: node, refData: refData, registry: registry, visited: visited, cache: cache
            ) else { return .keep(node) }
            return .descend(instance.node, instance.chainVisited)
        }
    }

    /// Expands a single ref node by cloning its target component.
    ///
    /// - Parameters:
    ///   - refNode: The `ref` node.
    ///   - registry: Component id → component.
    ///   - visited: The component ids already on this expansion chain.
    ///   - cache: The override-key resolvers built so far in this expansion, with the
    ///     registry's component loops; `nil` finds the loops afresh.
    /// - Returns: The expanded instance, or `refNode` for a circular or unresolved ref,
    ///   or for a node that is no `ref`.
    static func expandRef(
        refNode: PenNode,
        registry: [String: PenNode],
        visited: Set<String>,
        cache: ResolverCache? = nil
    ) -> PenNode {
        guard case .ref = refNode.kind else { return refNode }
        let cache = cache ?? ResolverCache(loops: ComponentLoopIndex(registry: registry))
        return expandNodes([refNode], registry: registry, visited: visited, cache: cache).first ?? refNode
    }

    /// Expands one instance a single level, as a detach writes it.
    ///
    /// The component is cloned and every override of the instance applied, exactly as a
    /// full expansion does before it reaches the instances nested inside — so an
    /// override on a nested instance patches that `ref` node, and one on a node inside
    /// it is handed down into its `descendants`, re-rooted on it (`badge/pip` becomes
    /// `pip` on `badge`). The nested `ref`s then stay refs, drawing just what they drew,
    /// except those naming one of `components`, which expand in turn by the same rule.
    ///
    /// - Parameters:
    ///   - refNode: The `ref` node.
    ///   - registry: Component id → component.
    ///   - cache: The override-key resolvers and component loops of this registry.
    ///   - components: The components whose nested instances expand too — the ones a
    ///     delete is removing; empty for a plain detach.
    /// - Returns: The instance's clone, ids prefixed with the ref's, or `refNode` for a
    ///   circular or unresolved ref, or for a node that is no `ref`.
    static func expandInstanceLevel(
        refNode: PenNode,
        registry: [String: PenNode],
        cache: ResolverCache,
        expandingNestedInstancesOf components: Set<String> = []
    ) -> PenNode {
        guard case let .ref(refData) = refNode.kind,
              let instance = prepareInstance(
                  refNode: refNode, refData: refData, registry: registry, visited: [], cache: cache
              )
        else { return refNode }
        return expandNodes(
            [instance.node], registry: registry, visited: instance.chainVisited, cache: cache,
            expandingOnly: components
        ).first ?? instance.node
    }

    /// Transfers positional properties from the ref node to the expanded component root.
    /// The ref node's properties take precedence when present.
    static func transferCommonProperties(
        from refCommon: PenNodeCommon,
        to componentCommon: PenNodeCommon
    ) -> PenNodeCommon {
        var result = componentCommon
        if refCommon.name != nil {
            result.name = refCommon.name
        }
        if refCommon.x != nil {
            result.x = refCommon.x
        }
        if refCommon.y != nil {
            result.y = refCommon.y
        }
        if refCommon.rotation != nil {
            result.rotation = refCommon.rotation
        }
        if refCommon.opacity != nil {
            result.opacity = refCommon.opacity
        }
        if refCommon.enabled != nil {
            result.enabled = refCommon.enabled
        }
        if refCommon.flipX != nil {
            result.flipX = refCommon.flipX
        }
        if refCommon.flipY != nil {
            result.flipY = refCommon.flipY
        }
        if refCommon.theme != nil {
            result.theme = refCommon.theme
        }
        if refCommon.layoutPosition != nil {
            result.layoutPosition = refCommon.layoutPosition
        }
        // The ref's own Woodcase-owned keys — an instance's lock, a dash it overrides on its
        // root — are laid over the component root's key by key (rule 6).
        result.metadata = PenMetadata.instanceRoot(of: componentCommon.metadata, under: refCommon.metadata)
        // Don't transfer reusable — the expanded node is not reusable
        result.reusable = nil
        return result
    }

    // MARK: - ID Prefixing

    /// Prefixes all IDs in the node tree with the given prefix.
    static func prefixIDs(in node: PenNode, prefix: String) -> PenNode {
        PenTreeRewrite.rewrite(node, context: ()) { current, _ in
            .descend(PenNode(id: "\(prefix)/\(current.id)", common: current.common, kind: current.kind, extras: current.extras), ())
        } ?? node
    }
}
