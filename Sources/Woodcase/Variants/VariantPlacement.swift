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
/// alignment reach the position, as they do where Pen draws the set. Every set in
/// that node is measured from one layout, or a few when its uses of those sets inside
/// groups feed back into it. The instances inside that set which write no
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

        /// The font registry's generation, since a face registered after a set was
        /// measured (a download that landed) changes where its instances are placed.
        var fontGeneration: Int = PenFontRegistry.generation
    }

    private let tables: Tables
    private let prepareFonts: (PenDocument) -> Void
    private let contexts: (String) -> PenNode?

    /// Set id → variant id → the variant's anchor in its parent, for the flowed ones.
    private var anchors: [String: [String: PenPoint]] = [:]

    /// How many layouts this placement has run: one per top-level node holding sets (and
    /// one per top-level set), however many sets a node holds, plus the passes a node
    /// needs while its own uses inside groups settle. Internal, for tests.
    private(set) var layoutCount = 0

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
            for pending in unmeasured(from: setID, loops: loops) where anchors[pending] == nil {
                measureGroup(of: pending, registry: registry, loops: loops)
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

    /// Measures a set together with every other set in the top-level node it sits in,
    /// from one layout of that node, so a board of many sets is laid out once, not once
    /// per set.
    ///
    /// The group's sets are held empty for the first layout. When the node draws a use of
    /// one of them inside a group, which sizes to its children, the node is laid out
    /// again with the anchors the pass found in place, until they stop changing, in at
    /// most one more pass than the group has sets: the answer is that of a full layout and
    /// does not depend on which set was asked for first. A mutual dependency among the
    /// sets never settles and keeps the last pass's answer. A node that draws no such use
    /// stays at one layout.
    private func measureGroup(of setID: String, registry: [String: PenNode], loops: ComponentLoopIndex) {
        let context = contexts(setID)
        var members: [PenNode] = []
        if let context {
            var pending = [context]
            while let node = pending.popLast() {
                if node.isVariantSet, loops.variants.sets[node.id] != nil, anchors[node.id] == nil, let set = registry[node.id] {
                    members.append(set)
                }
                pending.append(contentsOf: node.kind.inlineChildren)
            }
        }
        if !members.contains(where: { $0.id == setID }), let set = registry[setID] {
            members.append(set)
        }
        // Held empty while measuring, so no set is ever measured within itself.
        for member in members {
            anchors[member.id] = [:]
        }
        var flowed: [String: [Flowed]] = [:]
        for member in members {
            var list = Self.flowedVariants(of: member, loops: loops)
            if let context, let route = Self.path(to: member.id, in: context) {
                list = list.map { Flowed(id: $0.id, path: route + $0.path) }
            }
            if !list.isEmpty {
                flowed[member.id] = list
            }
        }
        guard !flowed.isEmpty, let source = context ?? members.first else { return }
        let isSensitive = context.map {
            Self.drawsMemberInGroup($0, members: Set(members.map(\.id)), registry: registry, loops: loops)
        } ?? false

        // A use of a member inside a group can size the node, so it is drawn at the
        // anchors the last pass found, until they stop changing. Each pass fixes at least
        // one more level of dependency, so a chain of n members settles within n + 1
        // passes; a cycle among them never does, and keeps the last pass's answer.
        var passes = 0
        while true {
            let found = layoutPass(of: source, flowed: flowed, registry: registry, loops: loops)
            passes += 1
            let changed = found.contains { anchors[$0.key] != $0.value }
            for (id, result) in found {
                anchors[id] = result
            }
            if !isSensitive || !changed || passes > members.count {
                break
            }
        }
    }

    /// Expands and lays out a node once, with whatever anchors are stored, and reads each
    /// flowed variant's anchor back.
    private func layoutPass(
        of source: PenNode, flowed: [String: [Flowed]], registry: [String: PenNode], loops: ComponentLoopIndex
    ) -> [String: [String: PenPoint]] {
        let expanded = PenRefExpander.expand(source, registry: registry, loops: loops, placement: self)
        let document = PenDocument(
            themes: tables.themes,
            variables: tables.variables,
            fonts: tables.fonts,
            children: [expanded]
        )
        let resolved = PenVariableResolver.resolve(document, theme: tables.theme)
        prepareFonts(resolved)
        layoutCount += 1
        let rects = PenLayoutEngine.layout(resolved)
        guard let root = resolved.firstPageChildren.first else { return [:] }

        var found: [String: [String: PenPoint]] = [:]
        for (id, list) in flowed {
            var result: [String: PenPoint] = [:]
            for variant in list {
                var node = root
                for index in variant.path {
                    let children = node.kind.inlineChildren
                    guard children.indices.contains(index) else { break }
                    node = children[index]
                }
                guard let rect = rects[node.id] else { continue }
                result[variant.id] = Self.anchor(of: node, at: rect, in: rects)
            }
            found[id] = result
        }
        return found
    }

    /// Whether a node's tree, with the components it draws, holds a use of one of the
    /// sets inside a group.
    ///
    /// A group sizes to the union of its children, so only there does a use's position
    /// feed the layout; a use elsewhere is placed by its parent, and the node needs no
    /// second pass. Conservative: a component is followed whether or not it is drawn.
    private static func drawsMemberInGroup(
        _ root: PenNode, members: Set<String>, registry: [String: PenNode], loops: ComponentLoopIndex
    ) -> Bool {
        var seen: Set<String> = []
        var pending: [(node: PenNode, inGroup: Bool)] = [(root, false)]
        while let (node, inGroup) = pending.popLast() {
            for name in node.renderedComponentIDs {
                if inGroup, members.contains(loops.variants.setOfMember[name] ?? name) {
                    return true
                }
                if let component = registry[loops.variants.setOfMember[name] ?? name],
                   seen.insert("\(name)|\(inGroup)").inserted
                {
                    pending.append((component, inGroup))
                }
            }
            var below = inGroup
            if case .group = node.kind {
                below = true
            }
            pending.append(contentsOf: node.kind.inlineChildren.map { ($0, below) })
        }
        return false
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
