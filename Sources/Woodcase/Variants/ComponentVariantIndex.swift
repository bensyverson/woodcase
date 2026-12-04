//
//  ComponentVariantIndex.swift
//  Woodcase
//

import Foundation

/// The variants sets of one component registry: which variant a `ref` draws, and which
/// set each variant belongs to.
struct ComponentVariantIndex: Friendly {
    /// Set id → the set.
    let sets: [String: ComponentVariantSet]

    /// Variant id → the id of its set.
    let setOfMember: [String: String]

    /// A registry with no variants sets.
    static let empty = ComponentVariantIndex(sets: [])

    /// Whether there is no set at all, so every `ref` means what it says.
    var isEmpty: Bool {
        sets.isEmpty
    }

    /// Indexes variants sets.
    ///
    /// - Parameter nodes: The set nodes, with their subtrees; any other node is ignored.
    init(sets nodes: [PenNode]) {
        var sets: [String: ComponentVariantSet] = [:]
        var owners: [String: String] = [:]
        for node in nodes.sorted(by: { $0.id < $1.id }) where node.isVariantSet {
            let set = ComponentVariantSet(node)
            sets[node.id] = set
            for member in set.members {
                owners[member.id] = node.id
            }
        }
        self.sets = sets
        setOfMember = owners
    }

    /// Indexes the sets of a registry of whole components.
    ///
    /// - Parameter registry: Component id → component, as
    ///   ``PenRefExpander/buildRegistry(from:)`` builds it.
    init(registry: [String: PenNode]) {
        self.init(sets: registry.values.filter(\.isVariantSet))
    }

    /// What stands for a component in the component graph: a variant's set, since a ref
    /// to a variant is a ref to its set; any other id itself.
    ///
    /// - Parameter id: A component id.
    /// - Returns: The graph vertex.
    func vertex(of id: String) -> String {
        setOfMember[id] ?? id
    }

    /// A `ref` payload as Pen holds it once loaded: one naming a variant names its set,
    /// asking for the variant's own axis values — which replace any it wrote.
    ///
    /// - Parameter data: The payload as written.
    /// - Returns: The payload; `data` itself when it names no variant.
    func canonical(_ data: PenNode.RefData) -> PenNode.RefData {
        guard let owner = setOfMember[data.ref],
              let member = sets[owner]?.members.first(where: { $0.id == data.ref })
        else { return data }
        var result = data
        result.ref = owner
        result.variant = member.values.isEmpty ? nil : member.values
        return result
    }

    /// The variant of a set a `ref` draws; see ``ComponentVariantSet/variant(asking:)``.
    ///
    /// - Parameters:
    ///   - set: The set's id.
    ///   - requested: The `ref`'s `variant`.
    /// - Returns: The variant's id, or `nil` for no such set or one with no variants.
    func variant(of set: String, asking requested: [String: String]?) -> String? {
        sets[set]?.variant(asking: requested)
    }

    /// A component with every `ref` in its tree in ``canonical(_:)`` form, so that an
    /// override of a nested ref's `variant` replaces what the ref asked, whichever way
    /// it was written.
    ///
    /// - Parameter component: The component, with its subtree.
    /// - Returns: The component.
    func canonicalizing(_ component: PenNode) -> PenNode {
        guard !setOfMember.isEmpty else { return component }
        return PenTreeRewrite.rewrite(component, context: ()) { node, _ in
            guard case let .ref(data) = node.kind else { return .descend(node, ()) }
            let canonical = canonical(data)
            guard canonical != data else { return .keep(node) }
            return .keep(PenNode(id: node.id, common: node.common, kind: .ref(canonical), extras: node.extras))
        } ?? component
    }
}
