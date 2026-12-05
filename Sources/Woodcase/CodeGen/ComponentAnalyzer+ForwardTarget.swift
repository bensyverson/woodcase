//
//  ComponentAnalyzer+ForwardTarget.swift
//  Woodcase
//

extension ComponentAnalyzer {
    /// How a `codegen.props` path stands against the nested components it walks through.
    enum Forwarding: Friendly {
        /// The path stays in the component, or names nothing at all.
        case local

        /// The path reaches a node of a nested component, which declares a prop that reads it.
        case forwards(ForwardTarget)

        /// The path reaches a node of a nested component, which declares no prop that reads it.
        case noInnerProp(NoInnerProp)
    }

    /// The nested prop a path forwards to.
    struct ForwardTarget: Friendly {
        /// The `ref` the path first walks through.
        var crossing: Crossing

        /// The inner component's prop that reads the same node and field.
        var propName: String

        /// The node the path finally reads, as the inner component holds it.
        var leaf: PenNode

        /// ``leaf`` as the instances the path walks through draw it, their own overrides applied.
        var drawn: PenNode

        /// The id path of the override, which the inner prop is keyed by without its first id.
        var key: [String]
    }

    /// A path that reaches a nested node with no prop to forward to.
    struct NoInnerProp: Friendly {
        /// The `ref` the path first walks through.
        var crossing: Crossing

        /// The node the path reads.
        var leaf: PenNode

        /// The field the path picks, `nil` for the node's first offer.
        var field: PropPath.Field?
    }

    /// How deep a chain of forwarding props is followed before it is taken for a loop.
    private static let forwardingDepthLimit = 8

    /// Resolves `path` from `root` and, where it walks through a `ref`, finds the nested
    /// component's prop it forwards to: the one whose own path reads the same node (the same
    /// id path inside the nested component) and the same field. For a path that crosses
    /// several refs the nested prop is itself a forwarding prop.
    static func forwarding(of path: String, from root: PenNode, entering nested: NestedComponents, depth: Int = 0) -> Forwarding {
        let resolved = resolvePath(path, from: root, entering: nested)
        guard let leaf = resolved.node, let crossing = resolved.crossings.first else { return .local }
        let rest = Array(resolved.key.dropFirst())
        let field = category(of: inferPropType(from: leaf, field: resolved.field).type)
        for declared in declaredProps(of: crossing.entry.declarer) ?? [] {
            let inner = resolvePath(declared.path, from: crossing.entry.root, entering: nested)
            guard let innerLeaf = inner.node, inner.key == rest,
                  category(of: inferPropType(from: innerLeaf, field: inner.field).type) == field
            else { continue }
            // An inner prop that itself forwards counts only where its own forward resolves.
            if !inner.crossings.isEmpty {
                guard depth < forwardingDepthLimit,
                      case .forwards = forwarding(of: declared.path, from: crossing.entry.root, entering: nested, depth: depth + 1)
                else { continue }
            }
            return .forwards(ForwardTarget(
                crossing: crossing, propName: declared.name, leaf: leaf, drawn: resolved.drawnNode ?? leaf, key: resolved.key
            ))
        }
        return .noInnerProp(NoInnerProp(crossing: crossing, leaf: leaf, field: resolved.field))
    }

    /// What of a node a prop of `type` reads: props read the same thing when they share this.
    private static func category(of type: PropType) -> PropPath.Field? {
        switch type {
        case .string: .content
        case .color, .imageURL: .fill
        case .icon: .icon
        case .boolean: nil
        }
    }
}
