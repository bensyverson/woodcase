//
//  EditableDocument+VariantChoice.swift
//  Woodcase
//

import Foundation

public extension EditableDocument {
    /// What an instance picks its variant from, as Pen resolves it: the first variants set
    /// its alias chain enters, the set's axes, and the values it asks for.
    ///
    /// The walk follows ``PenRefExpander``'s: a `ref` naming one variant asks that
    /// variant's set for the variant's values, replacing any `variant` it writes; an
    /// instance's `variant` replaces that of every alias it passes until a set uses it;
    /// and the document's own components and its imported ones (`L:Kit`) are read alike.
    ///
    /// - Parameter id: The instance's `ref` node, one the document stores.
    /// - Returns: The choice, or `nil` when the node is no instance or its chain reaches
    ///   no variants set — a plain component, one neither the document nor its imports
    ///   define, or a loop.
    func variantChoice(ofInstance id: String) -> VariantChoice? {
        guard case let .ref(data)? = node(id: id)?.kind else { return nil }
        return variantChoice(of: data)
    }

    /// What a `ref` payload picks its variant from; see ``variantChoice(ofInstance:)``.
    ///
    /// - Parameter data: The payload, such as a nested instance's as an expansion shows it.
    /// - Returns: The choice, or `nil` when its chain reaches no variants set.
    func variantChoice(of data: PenNode.RefData) -> VariantChoice? {
        let index = componentLoopIndex.variants
        let first = index.canonical(data)
        var requested = first.variant
        var reach: VariantChoice.Reach = first.ref == data.ref ? .set : .variant
        var id = first.ref
        var seen: Set<String> = []
        while seen.insert(id).inserted {
            if let set = index.sets[id] {
                return VariantChoice(setID: id, set: set, reach: reach, requested: requested)
            }
            guard case let .ref(inner)? = componentNode(id)?.kind else { return nil }
            let next = index.canonical(inner)
            requested = requested ?? next.variant
            id = next.ref
            reach = .alias
        }
        return nil
    }
}
