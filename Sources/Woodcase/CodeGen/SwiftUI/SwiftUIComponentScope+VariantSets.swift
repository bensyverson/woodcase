//
//  SwiftUIComponentScope+VariantSets.swift
//  Woodcase
//

extension SwiftUIComponentScope {
    /// This scope inside one variant of the set `component` — a resting variant or a state
    /// variant — whose tree is `variant`'s: each prop of the set's view bound at the node
    /// the variant's own binding names (``VariantNode/props``), where that node can carry
    /// it as the view declares it, so every variant's label still reads `label`. A prop
    /// the set's variants default differently falls back to this variant's own default
    /// (``SwiftUIProp/nilByDefault``). No slots are drawn: a set's view takes none.
    func drawing(_ component: SwiftUIComponent, variant: VariantNode) -> Self {
        var scope = drawing(component)
        let nodes = SwiftUIComponent.nodesByID(in: variant.sourceNode)
        var bound: [String: [SwiftUIProp]] = [:]
        for prop in component.props {
            guard let own = variant.props.first(where: { $0.name == prop.definition.name }),
                  let id = own.targetNodeID, let node = nodes[id]
            else { continue }
            var unemitted: [String] = []
            guard var read = SwiftUIProp(own, target: node, theme: theme, unemitted: &unemitted), read.kind == prop.kind,
                  read.paintsNothing == prop.paintsNothing, read.overlaysColor == prop.overlaysColor,
                  read.themedDefault == prop.themedDefault
            else { continue }
            if prop.nilByDefault {
                read.nilByDefault = true
                read.variantFallback = read.defaultValue
            }
            read.name = prop.name
            bound[id, default: []].append(read)
        }
        scope.bound = bound
        scope.slots = [:]
        return scope
    }
}
