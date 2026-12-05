//
//  SwiftUINodeEmitter+VariantSetCall.swift
//  Woodcase
//

extension SwiftUINodeEmitter {
    /// The call to a variants set's view that draws the instance, or why only an inlined
    /// copy can: `Chip(label: "Go", size: .large)`, a pinned interaction as
    /// `.penControlState(.hovered)` after it, the whole framed to the size of the variant
    /// the call draws.
    ///
    /// The instance asks Pen's variant for its values; the call draws it when its arguments
    /// dispatch to the same resting variant and its pinned state is one that variant draws
    /// (``VariantSetInstance/callDrawsDrawn``). The overrides are judged against that
    /// variant's own tree and props (``InstanceOverrides``), so one that no prop carries
    /// still forces the copy.
    func setCall(
        _ node: PenNode, to component: SwiftUIComponent, data: PenNode.RefData, in container: Container
    ) -> SwiftUIPendingView<Result<SwiftUIViewCode, Refusal>> {
        let overrides = InstanceOverrides(
            of: data, metadata: node.common.metadata, against: component.bindable, nested: scope.nested
        )
        guard let reading = overrides.variant, let view = SwiftUIVariantSetView(component) else {
            return .done(.failure(.variant))
        }
        guard reading.callDrawsDrawn else {
            return .done(.failure(reading.pinnedState.map(Refusal.state) ?? .variant))
        }
        guard overrides.unmapped.isEmpty else { return .done(.failure(.unmapped(overrides.unmapped))) }
        let root = reading.drawn.sourceNode
        guard let width = callSize(root, resized: overrides.rootWidth, axis: .width, in: container) else {
            return .done(.failure(.size(.width)))
        }
        guard let height = callSize(root, resized: overrides.rootHeight, axis: .height, in: container) else {
            return .done(.failure(.size(.height)))
        }
        var given: [(prop: SwiftUIProp, value: String)] = []
        for argument in overrides.arguments {
            guard let prop = component.props.first(where: { $0.definition.name == argument.name }),
                  let value = self.argument(argument.value, to: prop)
            else {
                return .done(.failure(.unmapped([argument.name])))
            }
            given.append((prop, value))
        }
        var arguments = callArguments(given, forwarding: node, to: component)
        arguments += view.parameters.compactMap { view.argument($0, value: reading.arguments[$0.axis.name]) }
        var modifiers: [SwiftUIViewCode.Modifier] = []
        if let pinned = reading.pinnedState {
            let state = view.variants.first { $0.resting.node.id == reading.restingVariantID }?
                .resting.states.first { $0.name == pinned }
            guard let state, let control = view.control, let pin = SwiftUIEmitter.pin(state, control: control, type: component.typeName) else {
                return .done(.failure(.state(pinned)))
            }
            arguments += pin.arguments
            modifiers += pin.modifiers.map { SwiftUIViewCode.Modifier($0) }
        }
        var call = SwiftUIViewCode(head: "\(component.typeName)(\(arguments.joined(separator: ", ")))")
        call.modifiers += modifiers + frameModifiers(width: width, height: height, alignment: .center)
        return .done(.success(call))
    }
}
