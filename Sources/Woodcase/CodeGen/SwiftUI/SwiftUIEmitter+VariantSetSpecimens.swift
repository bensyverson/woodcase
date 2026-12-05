//
//  SwiftUIEmitter+VariantSetSpecimens.swift
//  Woodcase
//

extension SwiftUIEmitter {
    /// The specimens of a variants set: each resting variant bare, then pinned in each state
    /// a caller can pin, every one framed to the size of the variant it draws (a set's views
    /// only prefer their sizes, as a component's do).
    ///
    /// A preview is named by the values it asks, then the state: `large, hover`. The
    /// catalog's caption is derived from the values themselves (``Pin/pins(_:)``): each
    /// parameter's enum case the variant asks, then the state it is pinned in.
    static func specimens(of view: SwiftUIVariantSetView, type: String) -> [Specimen] {
        var specimens: [Specimen] = []
        for variant in view.variants {
            let frame = ownFrame(of: variant.resting.node.sourceNode).map { "    \($0)" }
            let arguments = view.arguments(drawing: variant)
            let asked = view.parameters.compactMap { parameter in
                variant.resting.asks[parameter.axis.name].flatMap(parameter.caseName(of:))
                    .map { "\(type).\(parameter.enumName).\($0)" }
            }
            func specimen(state: StateDefinition?) -> Specimen? {
                var pinArguments: [String] = []
                var modifiers: [String] = []
                var pins = asked
                if let state {
                    guard let control = view.control, let pin = pin(state, control: control, type: type) else { return nil }
                    (pinArguments, modifiers) = (pin.arguments, pin.modifiers)
                    pins.append(pin.expression)
                }
                let name = [variant.label, state?.name].compactMap(\.self).joined(separator: ", ")
                var call = ["\(type)(\((arguments + pinArguments).joined(separator: ", ")))"]
                call += frame.map { [$0] } ?? []
                call += modifiers.map { "    \($0)" }
                return Specimen(name: name.isEmpty ? nil : name, pin: pins.isEmpty ? .bare : .pins(pins), call: call)
            }
            specimens += specimen(state: nil).map { [$0] } ?? []
            var seen: Set<String> = []
            let states = (variant.control?.faces.map(\.state) ?? []) + (variant.control?.effects ?? [])
            for state in states where seen.insert(state.name).inserted {
                specimens += specimen(state: state).map { [$0] } ?? []
            }
        }
        return specimens
    }

    /// What pins a view of `control` in `state`: the arguments and the modifiers a call
    /// adds, or `nil` when the bare call draws it or no call can say it.
    ///
    /// A hover, press or focus is `.penControlState(_:)`, a disabled state `.disabled(true)`,
    /// a toggle held off an `isOn` binding, and any other attribute a case of the view's
    /// own `Variant` enum. The `expression` is the value the catalog captions the specimen by
    /// (`PenControlState.hovered`, `Chip.Variant.open`, `PenCatalogIsOn(false)`).
    static func pin(
        _ state: StateDefinition, control: SwiftUIControl, type: String
    ) -> (arguments: [String], modifiers: [String], expression: String)? {
        switch state.trigger {
        case .hover: return ([], [".penControlState(.hovered)"], "PenControlState.hovered")
        case .pressed: return ([], [".penControlState(.pressed)"], "PenControlState.pressed")
        case .focused: return ([], [".penControlState(.focused)"], "PenControlState.focused")
        case .disabled: return ([], [".disabled(true)"], "PenControlState.disabled")
        case .attribute:
            if control.kind == .toggle, state.name == "off" {
                return (["isOn: .constant(false)"], [], "PenCatalogIsOn(false)")
            }
            let identifier = SwiftUIProp.identifier(state.name)
            guard control.cases.contains(identifier) else { return nil }
            return (["\(control.enumProperty): .\(identifier)"], [], "\(type).\(control.enumName).\(identifier)")
        }
    }
}
