//
//  NestedComponents.swift
//  Woodcase
//

/// The reusable nodes of a document, by id: what a `codegen.props` path enters when it walks
/// through a `ref` (``ComponentAnalyzer/resolveProp(_:from:entering:)``).
///
/// A `ref` to a plain component enters the component. A `ref` to a variants set, or to one
/// of its variants, enters the variant the ref draws — the one Pen's matching picks for the
/// axis values it asks (``ComponentVariantSet``), the same reading
/// ``VariantSetDefinition/instance(of:setID:)`` gives a call.
public struct NestedComponents: Friendly {
    /// No components: a path that crosses a `ref` resolves to nothing.
    public static let none = NestedComponents(registry: [:])

    /// What a `ref` enters.
    struct Entry: Friendly {
        /// The tree whose children a path continues through: the component, or the variant drawn.
        var root: PenNode

        /// The id of the component the `ref` names: the set's id for a set.
        var componentID: String

        /// The node whose `codegen.props` declare the props a call can take: the component,
        /// or the set (falling back to its first variant, as the set's analysis does).
        var declarer: PenNode

        /// The id of the variant drawn, for a set.
        var variantID: String?
    }

    /// A variants set with what a `ref` to it or its variants needs.
    private struct SetEntry: Friendly {
        var node: PenNode
        var matcher: ComponentVariantSet
        var trees: [String: PenNode]
    }

    private let registry: [String: PenNode]
    private var sets: [String: SetEntry] = [:]
    private var setOfVariant: [String: String] = [:]

    /// Reads the components out of a registry of reusable nodes by id
    /// (`PenRefExpander.buildRegistry(from:)`).
    public init(registry: [String: PenNode]) {
        self.registry = registry
        for node in registry.values where node.isVariantSet {
            let matcher = ComponentVariantSet(node)
            let trees = Dictionary(PenNode.inDocumentOrder([node]).map { ($0.id, $0) }) { first, _ in first }
            sets[node.id] = SetEntry(node: node, matcher: matcher, trees: trees)
            for member in matcher.members {
                setOfVariant[member.id] = node.id
            }
        }
    }

    /// Reads the components of a document.
    public init(document: PenDocument) {
        self.init(registry: PenRefExpander.buildRegistry(from: document.allPageChildren))
    }

    /// What a `ref` enters, or `nil` when it names no component the document holds or draws nothing.
    func entry(for data: PenNode.RefData) -> Entry? {
        if let set = sets[data.ref] ?? setOfVariant[data.ref].flatMap({ sets[$0] }) {
            let requested: [String: String]? = if data.ref == set.node.id {
                data.variant
            } else {
                set.matcher.members.first { $0.id == data.ref }?.values
            }
            guard let drawn = set.matcher.match(asking: requested), let tree = set.trees[drawn.id] else { return nil }
            let declarer = ComponentAnalyzer.declaredProps(of: set.node) != nil
                ? set.node
                : set.matcher.members.first.flatMap { set.trees[$0.id] } ?? set.node
            return Entry(root: tree, componentID: set.node.id, declarer: declarer, variantID: drawn.id)
        }
        guard let node = registry[data.ref] else { return nil }
        return Entry(root: node, componentID: node.id, declarer: node, variantID: nil)
    }
}
