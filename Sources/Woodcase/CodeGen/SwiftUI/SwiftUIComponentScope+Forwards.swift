//
//  SwiftUIComponentScope+Forwards.swift
//  Woodcase
//

extension SwiftUIComponentScope {
    /// Leaves out the props that forward to a prop the nested component's struct does not
    /// declare (the nested body cannot read it), so an instance that overrides one is
    /// inlined rather than called with an argument nothing takes; repeated, since the
    /// nested prop may itself have been a forward.
    mutating func dropUnforwardableProps() {
        var changed = true
        while changed {
            changed = false
            for id in components.keys.sorted() {
                guard let component = components[id] else { continue }
                let left = component.props.filter { prop in
                    guard let forward = prop.definition.forward else { return false }
                    return components[forward.componentID]?.props.contains { $0.definition.name == forward.propName } != true
                }
                if drop(Set(left.map(\.definition.name)), from: id) {
                    changed = true
                }
            }
        }
    }

    /// Leaves out the props that forward into an instance the component's body draws as an
    /// inlined copy rather than a call (an override of it no prop carries, a size no frame
    /// at the call gives), since nothing passes them on; an instance of the component that
    /// overrides one is then inlined, which draws it. Each body that forwards is drawn on
    /// trial to see which of its instances it inlines, again after every drop, since a drop
    /// strands the forwards that read the dropped prop.
    mutating func dropRefusedForwards() {
        var changed = true
        while changed {
            changed = false
            for id in components.keys.sorted() {
                guard let component = components[id], component.props.contains(where: { $0.definition.forward != nil }) else {
                    continue
                }
                var emitter = SwiftUINodeEmitter(diagnostics: nil)
                emitter.scope = drawing(component)
                _ = emitter.view(for: component.definition.sourceNode, in: .component)
                let refused = emitter.inlinedForwards.refIDs
                let names = component.props.filter { prop in
                    prop.definition.forward.map { refused.contains($0.refID) } ?? false
                }.map(\.definition.name)
                if drop(Set(names), from: id) {
                    changed = true
                }
            }
            if changed {
                dropUnforwardableProps()
            }
        }
    }

    /// Moves the props `names` of the component `id` from its struct to its unbound props,
    /// in prop order; whether any moved.
    private mutating func drop(_ names: Set<String>, from id: String) -> Bool {
        guard !names.isEmpty, let component = components[id] else { return false }
        components[id]?.unbound += component.props.map(\.definition).filter { names.contains($0.name) }
        components[id]?.props = component.props.filter { !names.contains($0.definition.name) }
        return true
    }
}
