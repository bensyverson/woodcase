//
//  VariantPlacement.swift
//  Woodcase
//

import Foundation

/// Where each variant sits inside its set, which is where an instance that writes no
/// `x` or `y` lands, each axis by itself.
///
/// A variant its parent places freely already writes that position. One a flex parent
/// lays out does not, so its set is expanded, resolved and laid out, on first use, and
/// the variant's position read back. A set inside a frame is laid out in place: the
/// top-level node it sits in is what is laid out, so an ancestor's `theme`, size and
/// alignment reach the position, as they do where Pen draws the set. The instances inside that set which write no
/// position are placed too, so the sets it renders are measured before it. See
/// `project/2026-12-03-pen-variants.md`.
///
/// Not `Sendable`: it belongs to the one expansion that made it.
final class VariantPlacement {
    /// What a set's layout reads from its document.
    struct Tables: Friendly {
        /// The variables, imported ones included.
        var variables: [String: PenVariable]?

        /// The theme axes, imported ones included.
        var themes: [String: [String]]?

        /// The theme axes pinned over the default.
        var theme: [String: String] = [:]

        /// The declared fonts, whose faces a set's texts are measured in.
        var fonts: [PenFontDeclaration]?
    }

    private let tables: Tables
    private let prepareFonts: (PenDocument) -> Void
    private let contexts: (String) -> PenNode?

    /// Set id → variant id → the variant's anchor in its parent, for the flowed ones.
    private var anchors: [String: [String: PenPoint]] = [:]

    /// Creates a placement for one expansion.
    ///
    /// - Parameters:
    ///   - tables: The variables and themes of the document being expanded.
    ///   - prepareFonts: Registers the fonts a resolved set names, before it is measured.
    ///   - contexts: A set's id → the top-level node it sits in, with its whole subtree;
    ///     `nil` for a set that is top-level itself, or that the document does not hold.
    init(
        tables: Tables,
        prepareFonts: @escaping (PenDocument) -> Void = { _ in },
        contexts: @escaping (String) -> PenNode? = { _ in nil }
    ) {
        self.tables = tables
        self.contexts = contexts
        self.prepareFonts = prepareFonts
    }

    /// The top-level node holding each variants set nested in some node of a tree.
    ///
    /// - Parameter roots: The tree's top-level nodes.
    /// - Returns: Set id → the top-level node it sits in; a top-level set has no entry.
    static func contexts(in roots: [PenNode]) -> [String: PenNode] {
        var result: [String: PenNode] = [:]
        for root in roots {
            var pending = root.kind.inlineChildren
            while let node = pending.popLast() {
                if node.isVariantSet, result[node.id] == nil {
                    result[node.id] = root
                }
                pending.append(contentsOf: node.kind.inlineChildren)
            }
        }
        return result
    }

    /// A component as an instance clones it: a variant its set lays out carries the
    /// position it was laid out at as its `x` and `y`.
    ///
    /// - Parameters:
    ///   - id: The component id.
    ///   - registry: Component id → component.
    ///   - loops: The registry's component loops and variants sets.
    /// - Returns: The component, or `nil` when the registry holds none by that id.
    func component(_ id: String, registry: [String: PenNode], loops: ComponentLoopIndex) -> PenNode? {
        guard var node = registry[id] else { return nil }
        guard let setID = loops.variants.setOfMember[id], registry[setID] != nil else { return node }
        if anchors[setID] == nil {
            // Deepest first, so no measurement waits on another: a chain of sets of any
            // length costs one level of recursion.
            for pending in unmeasured(from: setID, loops: loops) {
                guard let set = registry[pending] else { continue }
                // Held empty while measuring, so no set is ever measured within itself.
                anchors[pending] = [:]
                anchors[pending] = measure(set, registry: registry, loops: loops)
            }
        }
        guard let anchor = anchors[setID]?[id] else { return node }
        node.common.x = .literal(anchor.x)
        node.common.y = .literal(anchor.y)
        return node
    }

    /// The sets not yet measured that a set renders, however deep, each after those it
    /// renders itself, and the set last.
    ///
    /// An edge within a component loop is not followed: no expansion draws it
    /// (``ComponentLoopIndex/closesLoop(entering:onChain:)``).
    private func unmeasured(from setID: String, loops: ComponentLoopIndex) -> [String] {
        var order: [String] = []
        var seen: Set<String> = []
        var pending: [(id: String, isDone: Bool)] = [(setID, false)]
        while let (id, isDone) = pending.popLast() {
            if isDone {
                if loops.variants.sets[id] != nil, anchors[id] == nil {
                    order.append(id)
                }
                continue
            }
            guard seen.insert(id).inserted else { continue }
            pending.append((id, true))
            for target in loops.edges[id] ?? [] where loops.groupOf[id] == nil || loops.groupOf[id] != loops.groupOf[target] {
                pending.append((target, false))
            }
            // What the set's surroundings draw is laid out with it.
            if loops.variants.sets[id] != nil, let context = contexts(id) {
                for target in renderedTargets(of: context, loops: loops) {
                    pending.append((target, false))
                }
            }
        }
        return order
    }

    /// The sets a node's tree draws, by what its refs name.
    private func renderedTargets(of root: PenNode, loops: ComponentLoopIndex) -> [String] {
        var targets: [String] = []
        var pending = [root]
        while let node = pending.popLast() {
            for name in node.renderedComponentIDs {
                targets.append(loops.variants.setOfMember[name] ?? name)
            }
            pending.append(contentsOf: node.kind.inlineChildren)
        }
        return targets
    }

    /// The child indexes leading from a tree's root to the node with an id.
    private static func path(to id: String, in root: PenNode) -> [Int]? {
        var pending: [(node: PenNode, path: [Int])] = [(root, [])]
        while let (node, path) = pending.popLast() {
            if node.id == id {
                return path
            }
            for (index, child) in node.kind.inlineChildren.enumerated() {
                pending.append((child, path + [index]))
            }
        }
        return nil
    }

    /// The anchor of every variant of a set that a flex parent lays out.
    private func measure(_ set: PenNode, registry: [String: PenNode], loops: ComponentLoopIndex) -> [String: PenPoint] {
        var flowed = Self.flowedVariants(of: set, loops: loops)
        guard !flowed.isEmpty else { return [:] }
        var source = set
        if let context = contexts(set.id), let route = Self.path(to: set.id, in: context) {
            source = context
            flowed = flowed.map { Flowed(id: $0.id, path: route + $0.path) }
        }
        let expanded = PenRefExpander.expand(source, registry: registry, loops: loops, placement: self)
        let document = PenDocument(
            themes: tables.themes,
            variables: tables.variables,
            fonts: tables.fonts,
            children: [expanded]
        )
        let resolved = PenVariableResolver.resolve(document, theme: tables.theme)
        prepareFonts(resolved)
        let rects = PenLayoutEngine.layout(resolved)
        guard let root = resolved.firstPageChildren.first else { return [:] }

        var result: [String: PenPoint] = [:]
        for variant in flowed {
            var node = root
            for index in variant.path {
                let children = node.kind.inlineChildren
                guard children.indices.contains(index) else { break }
                node = children[index]
            }
            guard let rect = rects[node.id] else { continue }
            result[variant.id] = Self.anchor(of: node, at: rect, in: rects)
        }
        return result
    }

    /// A variant a flex parent lays out, and the child indexes leading to it from its set.
    private struct Flowed: Friendly {
        var id: String
        var path: [Int]
    }

    private static func flowedVariants(of set: PenNode, loops: ComponentLoopIndex) -> [Flowed] {
        var result: [Flowed] = []
        var pending: [(node: PenNode, path: [Int])] = [(set, [])]
        while let (parent, path) = pending.popLast() {
            let flows = PenLayoutEngine.extractLayoutProperties(parent).layout != .none
            for (index, child) in parent.kind.inlineChildren.enumerated() where !child.isVariantSet {
                guard child.common.marksComponent else {
                    pending.append((child, path + [index]))
                    continue
                }
                if flows, child.common.enabled?.literalValue != false, child.common.layoutPosition != .absolute,
                   loops.variants.setOfMember[child.id] == set.id
                {
                    result.append(Flowed(id: child.id, path: path + [index]))
                }
            }
        }
        return result
    }

    /// The point a laid-out node turns and flips about — its `x` and `y` — read back from
    /// the bounds its layout reports.
    private static func anchor(of node: PenNode, at rect: PenRect, in rects: [String: PenRect]) -> PenPoint {
        let box: PenRect = if case .group = node.kind {
            PenLayoutEngine.groupBox(of: node, in: rects)
        } else {
            PenRect(
                x: 0, y: 0,
                width: rect.unturnedSize?.width ?? rect.width, height: rect.unturnedSize?.height ?? rect.height
            )
        }
        let placed = PenLayoutEngine.freeRect(of: node, x: 0, y: 0, box: box)
        return PenPoint(x: rect.x - placed.x, y: rect.y - placed.y)
    }
}
