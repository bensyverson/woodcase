//
//  EditableDocument+VariantGuards.swift
//  Woodcase
//

import Foundation

/// Guards for variants (format 2.25): an authored write must not say what Pen would
/// read otherwise (``VariantWriteRefusal``). Only a `reusable` or a `variant` the writer
/// newly says is checked, so a file that already holds such a value takes other writes,
/// and a copy or a detach carries it (``EditOperation/InsertNode/Origin/carried``).
extension EditableDocument {
    /// Refuses a subtree about to be written whose `reusable` or `variant` values Pen
    /// would not read as written.
    ///
    /// - Parameters:
    ///   - subtree: The subtree, at any depth.
    ///   - parentID: The node it lands under, or `nil` for a page.
    ///   - origin: Where the subtree's values come from.
    /// - Throws: ``EditingError/variantWriteRefused(nodeID:reason:)``, for an authored
    ///   write (``WritePolicy/authored``).
    func refuseVariantWrites(
        in subtree: PenNode, under parentID: String?, origin: EditOperation.InsertNode.Origin = .authored
    ) throws {
        guard _writePolicy == .authored else { return }
        var written: [String: PenNode] = [:]
        var pending = [subtree]
        while let node = pending.popLast() {
            written[node.id] = node
            pending += node.kind.inlineChildren
        }
        let index = ComponentVariantIndex(sets: written.values.filter(\.isVariantSet))
        let holdings = CarriedHoldings(of: self)
        var walk: [(node: PenNode, set: PenNode?)] = [(subtree, enclosingVariantSet(parentID))]
        while let (node, set) = walk.popLast() {
            switch origin {
            case .authored:
                try refuseVariantWrite(node, replacing: nodes[node.id], in: set, written: written, index: index)
            case .carried:
                try refuseCarried(node, landingIn: set, written: written, index: index, holdings: holdings)
            }
            let inner: PenNode? = node.isVariantSet ? node : node.common.marksComponent ? nil : set
            walk += node.kind.inlineChildren.reversed().map { ($0, inner) }
        }
    }

    /// ``refuseVariantWrites(in:under:)`` for a write of one node already in the document.
    ///
    /// - Parameters:
    ///   - node: The node as it would be written.
    ///   - current: The node it replaces.
    /// - Throws: As ``refuseVariantWrites(in:under:)``.
    func refuseVariantWrite(_ node: PenNode, replacing current: PenNode) throws {
        guard _writePolicy == .authored else { return }
        try refuseVariantWrite(
            node, replacing: current, in: enclosingVariantSet(parents[node.id]), written: [:], index: .empty
        )
    }

    /// Refuses a move that would leave axis values read against no set, or against a set
    /// that does not declare them. What moves within its set, a set with its own variants,
    /// and values the new place reads as well pass.
    ///
    /// - Parameters:
    ///   - nodeID: The node moved.
    ///   - parentID: Where it goes; `nil` for a page, or for a slot's fill, which is in no
    ///     set.
    /// - Throws: As ``refuseVariantWrites(in:under:origin:)``.
    func refuseVariantMove(of nodeID: String, into parentID: String?) throws {
        guard _writePolicy == .authored else { return }
        let destination = enclosingVariantSet(parentID)
        guard destination?.id != enclosingVariantSet(parents[nodeID])?.id else { return }
        // The values read against the set outside the moved node: its own, and those under
        // it down to the next component or set.
        var pending = [nodeID]
        while let id = pending.popLast() {
            guard let node = nodes[id] else { continue }
            if node.isVariantSet {
                continue
            }
            if case .variantValues? = node.common.reusable, let reusable = node.common.reusable,
               let reason = Self.refusal(of: reusable, on: node, in: destination)
            {
                throw EditingError.variantWriteRefused(nodeID: id, reason: reason)
            }
            if !node.common.marksComponent {
                pending += (children[id] ?? []).reversed()
            }
        }
    }

    /// Refuses a node of a carried subtree whose axis values or variant request would be
    /// read against something that does not say them. A value passes when a variant of the
    /// set it lands in already says the same, or when the set, declared inside the carried
    /// subtree itself, declares it. Nothing is exempt for being nested.
    private func refuseCarried(
        _ node: PenNode, landingIn set: PenNode?, written: [String: PenNode], index: ComponentVariantIndex,
        holdings: CarriedHoldings
    ) throws {
        if let reusable = node.common.reusable,
           node.isVariantSet || !(set.map { (children[$0.id] ?? []).contains { nodes[$0]?.common.reusable == reusable } } ?? false),
           let reason = Self.refusal(of: reusable, on: node, in: set)
        {
            throw EditingError.variantWriteRefused(nodeID: node.id, reason: reason)
        }
        guard case let .ref(data) = node.kind else { return }
        try refuseOverrideVariants(
            of: data, ownerID: nodes[node.id] == nil ? nil : node.id, exempt: holdings.overrideAsks,
            written: written, index: index
        )
        guard let asked = data.variant, !asked.isEmpty,
              !holdsAsked(asked, of: data.ref, written: written, holdings: holdings),
              let reason = refusal(of: asked, on: data.ref, written: written, index: index)
        else { return }
        throw EditingError.variantWriteRefused(nodeID: node.id, reason: reason)
    }

    /// Whether the file, or the carried subtree, already says these axis values of a
    /// component: a ref or slot content asking the same, or a variant of the set carrying them.
    private func holdsAsked(
        _ asked: [String: String], of ref: String, written: [String: PenNode], holdings: CarriedHoldings
    ) -> Bool {
        // A ref in slot content asks the same, and moving it out onto the canvas types nothing.
        let ask = CarriedHoldings.Ask(ref: ref, variant: asked)
        if holdings.askedVariants.contains(ask) || holdings.overrideAsks.contains(ask) {
            return true
        }
        let variants = written[ref]?.kind.inlineChildren ?? (children[ref] ?? []).compactMap { nodes[$0] }
        return variants.contains { $0.common.reusable == .variantValues(asked) }
    }

    /// The variants set whose variants a child of `parentID` would be among.
    private func enclosingVariantSet(_ parentID: String?) -> PenNode? {
        var current = parentID
        var seen: Set<String> = []
        while let id = current, seen.insert(id).inserted, let node = nodes[id] {
            if node.isVariantSet {
                return node
            }
            if node.common.marksComponent {
                return nil
            }
            current = parents[id]
        }
        return nil
    }

    private func refuseVariantWrite(
        _ node: PenNode,
        replacing current: PenNode?,
        in set: PenNode?,
        written: [String: PenNode],
        index: ComponentVariantIndex
    ) throws {
        if let reusable = node.common.reusable, reusable != current?.common.reusable, let reason = Self.refusal(of: reusable, on: node, in: set) {
            throw EditingError.variantWriteRefused(nodeID: node.id, reason: reason)
        }
        guard case let .ref(data) = node.kind else { return }
        var exempt: Set<CarriedHoldings.Ask> = []
        if case let .ref(old)? = current?.kind {
            exempt = Set(overrideVariantAsks(of: old, ownerID: node.id).map(\.held))
        }
        try refuseOverrideVariants(
            of: data, ownerID: current == nil ? nil : node.id, exempt: exempt, written: written, index: index
        )
        guard let asked = data.variant, !asked.isEmpty else { return }
        if case let .ref(old)? = current?.kind, old.variant == data.variant {
            return
        }
        if let reason = refusal(of: asked, on: data.ref, written: written, index: index) {
            throw EditingError.variantWriteRefused(nodeID: node.id, reason: reason)
        }
    }

    /// What is wrong with a `reusable` on a node, among the variants of `set`.
    private static func refusal(of reusable: PenReusable, on node: PenNode, in set: PenNode?) -> VariantWriteRefusal? {
        if node.isVariantSet {
            switch reusable {
            case let .variantAxes(axes):
                for axis in axes.keys.sorted() {
                    let values = axes[axis] ?? []
                    if values.isEmpty {
                        return .emptyAxis(axis)
                    }
                    var seen: Set<String> = []
                    if let repeated = values.first(where: { !seen.insert($0).inserted }) {
                        return .repeatedValue(axis: axis, value: repeated)
                    }
                }
                return nil
            case let .variantValues(values):
                return values.isEmpty ? nil : .setTakesAxes
            case .flag:
                return .setTakesAxes
            }
        }
        switch reusable {
        case .flag:
            return nil
        case .variantAxes:
            return .axesOutsideSet
        case let .variantValues(values):
            guard let set else { return .valuesOutsideSet }
            return undeclared(values, by: set)
        }
    }

    /// The first axis or value, in axis order, that a set does not declare.
    static func undeclared(_ values: [String: String], by set: PenNode) -> VariantWriteRefusal? {
        let declared = set.declaredAxes
        for axis in values.keys.sorted() {
            guard let value = values[axis], declared[axis]?.contains(value) != true else { continue }
            return .undeclared(setID: set.id, axis: axis, value: value, declared: declared)
        }
        return nil
    }

    /// What is wrong with a `ref` asking for these axis values of a component. A
    /// component the document does not hold yet is not judged.
    func refusal(
        of asked: [String: String],
        on ref: String,
        written: [String: PenNode],
        index: ComponentVariantIndex
    ) -> VariantWriteRefusal? {
        switch variantTarget(of: ref, written: written, index: index) {
        case .unknown: nil
        case let .plain(id): .refNotASet(targetID: id)
        case let .variant(setID): .refToVariant(setID: setID)
        case let .set(set): Self.undeclared(asked, by: set)
        }
    }
}
