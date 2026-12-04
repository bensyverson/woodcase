//
//  EditableDocument+VariantTarget.swift
//  Woodcase
//

import Foundation

extension EditableDocument {
    /// What a `ref`'s `variant` would reach, following alias chains.
    enum VariantTarget: Friendly {
        /// The chain leaves what the document holds.
        case unknown

        /// The chain ends at a component that is no variants set.
        case plain(id: String)

        /// The `ref` names a variant itself, whose values replace what it asks.
        case variant(setID: String)

        /// The chain reaches a variants set.
        case set(PenNode)
    }

    /// What a `ref` naming a component asks its `variant` of.
    ///
    /// An alias that ends at a variant asks that variant's set, as Pen holds it.
    ///
    /// - Parameters:
    ///   - ref: The component id the `ref` names.
    ///   - written: Nodes about to be written, by id, which win over the document's.
    ///   - index: The variants sets among `written`.
    /// - Returns: The target.
    func variantTarget(
        of ref: String,
        written: [String: PenNode] = [:],
        index: ComponentVariantIndex = .empty
    ) -> VariantTarget {
        func node(_ id: String) -> PenNode? {
            written[id] ?? componentNode(id)
        }
        var id = ref
        var seen: Set<String> = []
        while seen.insert(id).inserted, let found = node(id) {
            if found.isVariantSet {
                return .set(found)
            }
            if let owner = written[id] != nil ? index.setOfMember[id] : variantSetID(owning: id), let set = node(owner) {
                return id == ref ? .variant(setID: owner) : .set(set)
            }
            guard case let .ref(data) = found.kind else { return .plain(id: id) }
            id = data.ref
        }
        return .unknown
    }
}

extension PenNode {
    /// A variants set's axes, each with its values; empty for any other node.
    var declaredAxes: [String: [String]] {
        if case let .variantAxes(axes) = common.reusable {
            return axes
        }
        return [:]
    }
}
