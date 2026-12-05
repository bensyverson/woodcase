//
//  ComponentAnalyzer+Forwarding.swift
//  Woodcase
//

extension ComponentAnalyzer {
    /// Resolves the props whose paths walk through a nested `ref`, now that every
    /// component's own props are known.
    ///
    /// Such a prop forwards to the prop of the nested component that reads the same node
    /// (``forwarding(of:from:entering:depth:)``): its type is that prop's, its default is
    /// the nested `ref`'s own override of the field where it has one and otherwise that
    /// prop's default, and its target is the override's ID path. A path to a nested node
    /// with no prop to forward to leaves the prop out, so an instance that overrides the
    /// node is inlined. A chain of forwards is resolved from the innermost out, a pass at a
    /// time.
    ///
    /// - Parameters:
    ///   - components: The components, whose forwarding props this fills in.
    ///   - nested: The document's components.
    static func resolveForwardingProps(of components: inout [ComponentDefinition], entering nested: NestedComponents) {
        var pending: [(component: Int, prop: Int, target: ForwardTarget)] = []
        var dropped: [Int: Set<String>] = [:]
        for index in components.indices where !components[index].isVariantSet {
            for (position, prop) in components[index].props.enumerated() where prop.targetNodeID == nil {
                switch forwarding(of: prop.path, from: components[index].sourceNode, entering: nested) {
                case .local: continue
                case .noInnerProp: dropped[index, default: []].insert(prop.name)
                case let .forwards(target): pending.append((index, position, target))
                }
            }
        }
        // Each pass resolves what the forwards it reads have resolved; a chain is as long as
        // the deepest nesting.
        while !pending.isEmpty {
            let before = pending.count
            pending.removeAll { entry in
                guard let resolved = forwarded(entry.target, in: components) else { return false }
                var prop = components[entry.component].props[entry.prop]
                prop.type = resolved.type
                prop.defaultValue = resolved.defaultValue
                prop.targetNodeID = entry.target.key.joined(separator: "/")
                prop.forward = PropForward(
                    refID: entry.target.crossing.ref.id,
                    componentID: entry.target.crossing.entry.componentID,
                    propName: entry.target.propName,
                    leaf: entry.target.drawn
                )
                components[entry.component].props[entry.prop] = prop
                return true
            }
            if pending.count == before {
                break
            }
        }
        for entry in pending {
            dropped[entry.component, default: []].insert(components[entry.component].props[entry.prop].name)
        }
        for (index, names) in dropped {
            components[index].props.removeAll { names.contains($0.name) && $0.targetNodeID == nil }
        }
    }

    /// The type and default a forward takes from the nested prop it reads, or `nil` while
    /// that prop is itself a forward not yet resolved.
    private static func forwarded(
        _ target: ForwardTarget, in components: [ComponentDefinition]
    ) -> (type: PropType, defaultValue: AnyCodable?)? {
        let entry = target.crossing.entry
        guard let inner = components.first(where: { $0.id == entry.componentID }) else { return nil }
        let props = inner.variantSet.map { set in
            set.members.first { $0.id == entry.variantID }?.props ?? []
        } ?? inner.props
        guard let prop = props.first(where: { $0.name == target.propName }), prop.targetNodeID != nil else { return nil }
        // The nested ref's own override of the field is what the component draws.
        let key = Array(target.key.dropFirst()).joined(separator: "/")
        let stand = ComponentDefinition(
            id: "", name: "", sourceNode: target.leaf,
            props: [PropDefinition(name: prop.name, path: "", type: prop.type, defaultValue: nil, targetNodeID: key)],
            actions: [], bindings: []
        )
        let override = target.crossing.data.descendants?[key]
        let drawn = override.flatMap { PropMapper.map(overrides: [key: $0], to: stand).first?.value }
        return (prop.type, drawn.map(defaultValue(of:)) ?? prop.defaultValue)
    }

    /// A mapped override read as a prop's default.
    private static func defaultValue(of value: PropMapper.Value) -> AnyCodable {
        switch value {
        case let .string(text): .string(text)
        case let .color(.literal(hex)): .string(hex)
        case let .color(.variable(name)): .string("$\(name)")
        case let .imageURL(url): .string(url)
        case let .icon(name): .string(name)
        case let .boolean(flag): .bool(flag)
        }
    }
}
