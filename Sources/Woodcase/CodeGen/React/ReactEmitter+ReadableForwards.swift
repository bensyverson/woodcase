//
//  ReactEmitter+ReadableForwards.swift
//  Woodcase
//

extension ReactEmitter {
    /// Leaves out the props that forward to a prop the nested component does not declare in
    /// React; whether any was left out.
    static func dropStrandedForwards(from components: inout [ComponentDefinition]) -> Bool {
        var changed = false
        for index in components.indices {
            let kept = components[index].props.filter { prop in
                guard let forward = prop.forward else { return true }
                return components.first { $0.id == forward.componentID }?.props.contains { $0.name == forward.propName } == true
            }
            if kept.count != components[index].props.count {
                components[index].props = kept
                changed = true
            }
        }
        return changed
    }

    /// Leaves out the props that forward into an instance the component's body draws as an
    /// inlined copy rather than a tag (``drawsInline(_:data:in:)``), since nothing passes
    /// them on; an instance of the component that overrides one is then inlined, which draws
    /// it. Whether any was left out.
    static func dropRefusedForwards(from components: inout [ComponentDefinition]) -> Bool {
        let registry = componentRegistry(components)
        var changed = false
        for index in components.indices where components[index].props.contains(where: { $0.forward != nil }) {
            let placed = InstanceOverrides.placedNodes(in: components[index].sourceNode)
            let kept = components[index].props.filter { prop in
                guard let forward = prop.forward else { return true }
                guard let node = placed[forward.refID]?.node, case let .ref(data) = node.kind else { return false }
                return !drawsInline(node, data: data, in: registry)
            }
            if kept.count != components[index].props.count {
                components[index].props = kept
                changed = true
            }
        }
        return changed
    }

    /// Whether ``emitRef(_:data:component:indent:ctx:isRoot:)`` draws the instance `node` as
    /// an inlined copy of its component rather than a tag, judged against `registry`
    /// (``componentRegistry(_:)``).
    static func drawsInline(_ node: PenNode, data: PenNode.RefData, in registry: [String: ComponentDefinition]) -> Bool {
        guard let component = registry[data.ref] else { return true }
        if component.isVariantSet {
            guard let call = variantCall(of: data, to: component) else { return true }
            let (use, reason) = variantCallUse(of: node, data: data, call: call, entering: nested(of: registry))
            return use.drawsAnew || reason != nil
        }
        return instanceUse(of: node, data: data, component: component, entering: nested(of: registry)).drawsAnew
    }
}
