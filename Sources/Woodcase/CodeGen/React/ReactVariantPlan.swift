//
//  ReactVariantPlan.swift
//  Woodcase
//

/// How React writes one variants set: the render function and the CSS scope of each
/// resting variant, and the prop each parameter axis becomes.
///
/// A render function is the existing component emission over a plain component the plan
/// builds from a resting variant: its tree, the props bound in it, its role and its
/// states. So a variant's states reach `states.css` through the same ``StateEmitter`` as a
/// plain component's, scoped by the variant's own name (`wc-button-large`), and a state's
/// rule applies only where that variant is drawn.
struct ReactVariantPlan: Friendly {
    /// One resting variant as a plain component.
    struct Renderable: Friendly {
        /// The variant as a component: named for its render function, which scopes its CSS.
        var component: ComponentDefinition

        /// The parameter values it asks for, by axis name; an omitted axis is a wildcard.
        var asks: [String: String]
    }

    /// The set, as a component.
    let set: ComponentDefinition

    /// What the analysis read of the set.
    let definition: VariantSetDefinition

    /// The prop name each parameter axis takes, by axis name.
    let axisNames: [String: String]

    /// The resting variants, in dispatch order.
    let renderables: [Renderable]

    /// Whether the set draws one variant whatever the props say, so the component is that
    /// variant's render function and there is nothing to dispatch.
    var isSingle: Bool {
        renderables.count == 1
    }

    /// The names a slot may not take: the props the axes became.
    var reservedNames: Set<String> {
        Set(axisNames.values)
    }

    /// Plans `set`.
    ///
    /// - Parameter set: A component with a ``ComponentDefinition/variantSet``.
    init?(_ set: ComponentDefinition) {
        guard let definition = set.variantSet else { return nil }
        self.set = set
        self.definition = definition
        let taken = ReactSlot.reservedNames
            .union(ReactSlot.keywords)
            .union(set.props.map(\.name))
            .union(definition.variants.flatMap { $0.node.props.map(\.name) })
            .union(definition.variants.flatMap { $0.states.filter(\.isStructural).map(\.name) })
        axisNames = Self.axisNames(of: definition.parameters, avoiding: taken)

        var functionNames: Set<String> = []
        let single = definition.variants.count == 1
        renderables = definition.variants.enumerated().map { index, variant in
            let name: String = if single {
                set.name
            } else {
                CodeGenName.numbered(set.name + Self.suffix(of: variant, parameters: definition.parameters, index: index)) {
                    functionNames.contains($0)
                }
            }
            functionNames.insert(name)
            let component = ComponentDefinition(
                id: set.id, name: name, sourceNode: variant.node.sourceNode, props: variant.node.props,
                actions: set.actions, bindings: set.bindings, role: set.role, states: variant.states
            )
            return Renderable(component: component, asks: variant.asks)
        }
    }

    /// The prop for each parameter axis: the axis's name as a lower camel case identifier,
    /// followed by `Variant` (then a number) when a prop, a reserved word or another axis
    /// already has it.
    private static func axisNames(of parameters: [VariantParameter], avoiding reserved: Set<String>) -> [String: String] {
        var taken = reserved
        var names: [String: String] = [:]
        for parameter in parameters {
            let base = ReactSlot.propName(parameter.name)
            var name = base
            var counter = 1
            while taken.contains(name) {
                name = counter == 1 ? base + "Variant" : base + "Variant\(counter)"
                counter += 1
            }
            taken.insert(name)
            names[parameter.name] = name
        }
        return names
    }

    /// The part of a render function's name that says which variant it draws: the values it
    /// asks for, in the set's axis order; its position when it asks none.
    private static func suffix(of variant: RestingVariant, parameters: [VariantParameter], index: Int) -> String {
        let words = parameters.compactMap { variant.asks[$0.name] }.map { CodeGenName.typeName($0) }.joined()
        return words.isEmpty ? "Variant\(index + 1)" : words
    }

    /// The set's own interface: its props, the structural states of its variants and its
    /// role, which every render function takes.
    var interfaceComponent: ComponentDefinition {
        var shell = set
        var seen: Set<String> = []
        shell.states = renderables.flatMap { $0.component.states.filter(\.isStructural) }.filter { seen.insert($0.name).inserted }
        return shell
    }

    /// The slots of every variant, by name: the first of each name.
    var slots: [ReactSlot] {
        var seen: Set<String> = []
        return renderables.flatMap { ReactSlot.slots(of: $0.component, reserving: reservedNames) }.filter { seen.insert($0.name).inserted }
    }

    /// The `interface` lines of the axis props: each a union of its values, optional.
    var parameterLines: [String] {
        definition.parameters.compactMap { parameter in
            guard let name = axisNames[parameter.name] else { return nil }
            let union = parameter.values.map(ReactEmitter.jsStringLiteral).joined(separator: " | ")
            return "  \(name)?: \(union);"
        }
    }
}
