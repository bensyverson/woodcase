//
//  ReactEmitter+VariantSetRef.swift
//  Woodcase
//

extension ReactEmitter {
    /// An instance of a variants set, or of one of its variants, read as a call.
    struct VariantCall: Friendly {
        /// The set's plan, whose component the call is to.
        var plan: ReactVariantPlan

        /// The set as the variant the instance draws: its tree and the props bound in it,
        /// which the instance's overrides are judged and mapped against.
        var drawn: ComponentDefinition

        /// The props the call writes for the instance's parameter values and pinned state.
        var attributes: [String]

        /// Why the instance cannot be a call, when it cannot: what the call would draw is not
        /// what the instance draws.
        var inlineReason: String?
    }

    /// Reads a `ref` to `set`, or to one of its variants, as a call.
    ///
    /// The call has a prop for each parameter axis whose value is not the default, and for a
    /// pinned state the existing machinery can pin (``pinningAttribute(of:in:)``). It cannot
    /// stand for the instance when the instance asks a state React cannot pin, or one the
    /// designer did not draw for its values: the call would draw another variant.
    ///
    /// - Parameters:
    ///   - data: The `ref` payload.
    ///   - set: The set's component.
    /// - Returns: The call, or `nil` when the set draws nothing.
    static func variantCall(of data: PenNode.RefData, to set: ComponentDefinition) -> VariantCall? {
        guard let plan = ReactVariantPlan(set), let instance = set.variantInstance(of: data) else { return nil }
        var attributes: [String] = plan.definition.parameters.compactMap { parameter in
            guard let value = instance.arguments[parameter.name], let name = plan.axisNames[parameter.name] else { return nil }
            return "\(name)=\(jsxAttributeValue(.string(value)))"
        }
        var inlineReason: String?
        if let pinned = instance.pinnedState {
            if let attribute = pinningAttribute(of: instance, in: plan) {
                attributes.append(attribute)
            } else {
                inlineReason = "React cannot pin the '\(pinned)' state: the browser applies it, and no prop sets it"
            }
        }
        if inlineReason == nil, !instance.callDrawsDrawn {
            inlineReason = "no call draws it: the designer drew no '\(instance.pinnedState ?? "resting")' variant for those values"
        }
        return VariantCall(plan: plan, drawn: set.drawing(instance), attributes: attributes, inlineReason: inlineReason)
    }

    /// The prop that pins the state `instance` asks, where the component has one: a
    /// structural state's own boolean (a tab bar's `selected` names it), and `disabled` on a
    /// role that draws a `<button>`, where the designer's `:disabled` state is the browser's.
    /// A pointer or focus state has none, and neither has an attribute state.
    ///
    /// - Returns: The attribute, or `nil` when none pins the state.
    private static func pinningAttribute(of instance: VariantSetInstance, in plan: ReactVariantPlan) -> String? {
        guard let pinned = instance.pinnedState,
              let resting = plan.definition.variants.first(where: { $0.node.id == instance.restingVariantID }),
              let state = resting.states.first(where: { $0.name == pinned })
        else { return nil }
        if state.isStructural {
            return plan.set.role == .tabBar ? "selected=\(jsxAttributeValue(.string(state.name)))" : state.name
        }
        if state.trigger == .disabled, plan.set.role == .button || plan.set.role == .toggle {
            return "disabled"
        }
        return nil
    }

    /// A `ref` to a variants set, or to one of its variants.
    ///
    /// A set that draws nothing is still a component, one that renders `null`, so its
    /// instance is a bare call.
    ///
    /// - Returns: The steps left: a slot fill's content, or the inlined tree.
    static func emitVariantSetRef(
        _ node: PenNode,
        data: PenNode.RefData,
        set: ComponentDefinition,
        enclosing: ComponentDefinition,
        indent: Int,
        ctx: EmitContext
    ) -> [ReactEmitStep] {
        if let call = variantCall(of: data, to: set) {
            return emitVariantCall(node, data: data, call: call, enclosing: enclosing, indent: indent, ctx: ctx)
        }
        ctx.componentRefs.insert(set.name)
        let empty = ComponentCall(name: set.name, component: nil, slots: [], fills: [:])
        return emitComponentRef(data: data, call: empty, enclosing: enclosing, indent: indent, ctx: ctx)
    }

    /// The descendants whose overrides set a property no prop of the variant carries: the
    /// text's copy a `label` prop carries is not its color.
    ///
    /// A plain component's instance is judged by node alone (React drops the other
    /// properties of a node a prop reads, as it always has); a set's is judged by property,
    /// as ``InstanceOverrides`` does, so a variant's call never draws less than the instance.
    private static func uncarriedOverrides(
        of node: PenNode, data: PenNode.RefData, call: VariantCall, slots use: InstanceUse
    ) -> [String] {
        guard let descendants = data.descendants, !descendants.isEmpty else { return [] }
        let overrides = InstanceOverrides(
            of: data, metadata: node.common.metadata, against: call.drawn, slots: Set(use.slots.map(\.frame.id))
        )
        return overrides.unmapped.filter { descendants[$0] != nil }
    }

    /// How the instance `node` of a set uses the call `call`, and why it cannot be the call
    /// when it cannot (beside ``InstanceUse/drawsAnew``): a state no call draws, or an
    /// override no prop of the variant carries.
    static func variantCallUse(
        of node: PenNode, data: PenNode.RefData, call: VariantCall, entering nested: NestedComponents = .none
    ) -> (use: InstanceUse, reason: String?) {
        let use = instanceUse(of: node, data: data, component: call.drawn, reserving: call.plan.reservedNames, entering: nested)
        guard call.inlineReason == nil, !use.drawsAnew else { return (use, call.inlineReason) }
        let uncarried = uncarriedOverrides(of: node, data: data, call: call, slots: use)
        return (use, uncarried.isEmpty ? nil : "unmapped descendant overrides: \(uncarried.joined(separator: ", "))")
    }

    /// An instance of a variants set: a call to the set's component, or the variant it draws
    /// inlined, with a warning, when an override no prop carries or a state no call draws
    /// forces the copy.
    ///
    /// - Parameters:
    ///   - node: The `ref` node.
    ///   - data: Its payload.
    ///   - call: The instance read as a call.
    ///   - enclosing: The component whose markup the instance is part of.
    ///   - indent: Its indentation, in spaces.
    ///   - ctx: The file's context.
    /// - Returns: The steps left: a slot fill's content, or the inlined tree.
    static func emitVariantCall(
        _ node: PenNode,
        data: PenNode.RefData,
        call: VariantCall,
        enclosing: ComponentDefinition,
        indent: Int,
        ctx: EmitContext
    ) -> [ReactEmitStep] {
        let name = call.plan.set.name
        let (use, reason) = variantCallUse(of: node, data: data, call: call, entering: ctx.nested)
        if use.drawsAnew || reason != nil {
            warnDroppedForwards(of: node, in: enclosing, ctx: ctx)
            return emitInlinedRef(
                node, data: data, component: call.drawn, componentName: name,
                reason: use.drawsAnew ? nil : reason, indent: indent, ctx: ctx
            )
        }
        ctx.componentRefs.insert(name)
        let componentCall = ComponentCall(
            name: name, component: call.drawn, slots: use.slots, fills: use.fills, attributes: call.attributes, refID: node.id
        )
        return emitComponentRef(data: data, call: componentCall, enclosing: enclosing, indent: indent, ctx: ctx)
    }
}
