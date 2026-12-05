//
//  ReactEmitter+VariantSets.swift
//  Woodcase
//

extension ReactEmitter {
    /// THE GATE: the components this emitter writes. React writes a variants set as one
    /// component (``ReactVariantPlan``), so every component passes.
    ///
    /// - Parameter components: The analyzed components.
    /// - Returns: The components to emit.
    static func emittable(_ components: [ComponentDefinition]) -> [ComponentDefinition] {
        components
    }

    /// The gate for a selection of definitions (``emittable(_:)``): a set asked for is its
    /// component.
    ///
    /// - Parameter selection: The definitions asked for.
    /// - Returns: The selection to emit.
    static func emittable(_ selection: DefinitionSelection) -> DefinitionSelection {
        selection
    }

    /// What an instance's `ref` names, by id: each component under its own id, and a variants
    /// set also under the id of each of its variants, which Pen reads as the set with that
    /// variant's values.
    ///
    /// - Parameter components: The components the emit writes.
    /// - Returns: The registry; where two share an id, the first.
    static func componentRegistry(_ components: [ComponentDefinition]) -> [String: ComponentDefinition] {
        var registry: [String: ComponentDefinition] = [:]
        for component in components {
            registry[component.id] = registry[component.id] ?? component
        }
        for component in components {
            for member in component.variantSet?.members ?? [] where registry[member.id] == nil {
                registry[member.id] = component
            }
        }
        return registry
    }

    /// The components of `registry` as the nested instances inside them are judged against
    /// (``InstanceOverrides/changedProperties(of:at:in:entering:)``).
    static func nested(of registry: [String: ComponentDefinition]) -> NestedComponents {
        var nodes: [String: PenNode] = [:]
        for component in registry.values {
            nodes[component.id] = component.sourceNode
        }
        return NestedComponents(registry: nodes)
    }

    /// The components whose states `states.css` writes: each plain component, and for a
    /// variants set each resting variant as a component of its own, so a state's rule is
    /// scoped to the variant drawn (`wc-button-large`) rather than to the set.
    ///
    /// - Parameter components: The components the emit writes.
    /// - Returns: The components to write state CSS for.
    static func stateScopes(of components: [ComponentDefinition]) -> [ComponentDefinition] {
        components.flatMap { component -> [ComponentDefinition] in
            guard let plan = ReactVariantPlan(component) else { return [component] }
            return plan.renderables.map(\.component)
        }
    }
}
