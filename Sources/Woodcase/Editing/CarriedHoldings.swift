//
//  CarriedHoldings.swift
//  Woodcase
//

import Foundation

/// What a document already holds that a carried insert may bring again, indexed once per
/// insert and only when a carried node asks, so judging a large clip stays linear in the
/// document rather than multiplying by the clip.
final class CarriedHoldings {
    /// A ref's request: the component and the axis values asked of it, and for an entry
    /// in an instance's `descendants`, the key of the nested instance it patches.
    struct Ask: Hashable {
        /// The key of the nested instance an override entry patches; `nil` for a ref's own
        /// request and for one in slot content, whose filling node a duplicate re-ids.
        var nested: String?

        /// The component or set the ref names.
        var ref: String
        /// The axis values it asks.
        var variant: [String: String]

        /// A request of `ref`, as a ref's own or one in slot content unless `nested` says
        /// otherwise.
        init(nested: String? = nil, ref: String, variant: [String: String]) {
            self.nested = nested
            self.ref = ref
            self.variant = variant
        }
    }

    /// A node type and the `reusable` a node of it holds.
    struct Held: Hashable {
        /// The node's type.
        var type: PenNode.NodeType?
        /// Its `reusable`.
        var reusable: PenReusable
    }

    private unowned let document: EditableDocument

    /// Indexes lazily over `document`.
    init(of document: EditableDocument) {
        self.document = document
    }

    /// Every variant request a ref of the document makes.
    lazy var askedVariants: Set<Ask> = Set(document.nodes.values.compactMap { node in
        guard case let .ref(data) = node.kind, let variant = data.variant else { return nil }
        return Ask(ref: data.ref, variant: variant)
    })

    /// Every variant request an instance's overrides make, nested or in slot content.
    lazy var overrideAsks: Set<Ask> = Set(document.nodes.values.flatMap { node -> [Ask] in
        guard case let .ref(data) = node.kind else { return [] }
        return document.overrideVariantAsks(of: data, ownerID: node.id).map(\.held)
    })

    /// Every `reusable` a node of the document holds, by node type.
    lazy var reusables: Set<Held> = Set(document.nodes.values.compactMap { node in
        node.common.reusable.map { Held(type: node.kind.nodeType, reusable: $0) }
    })
}
