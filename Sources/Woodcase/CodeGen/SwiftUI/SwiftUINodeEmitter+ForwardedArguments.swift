//
//  SwiftUINodeEmitter+ForwardedArguments.swift
//  Woodcase
//

extension SwiftUINodeEmitter {
    /// The arguments of a call to `component` from the instance `node`, written in the order
    /// the init declares its parameters.
    ///
    /// `given` are the values the instance's own overrides set. Where the component being
    /// written declares a prop that forwards into this instance (``PropForward``), the call
    /// passes that prop on instead (`ActionButton(label: buttonLabel)`), over any literal
    /// the instance's overrides would have given the same prop.
    ///
    /// - Parameters:
    ///   - given: The props the overrides set, with each value as the call writes it.
    ///   - node: The instance's `ref` node.
    ///   - component: The component the call names.
    func callArguments(
        _ given: [(prop: SwiftUIProp, value: String)], forwarding node: PenNode, to component: SwiftUIComponent
    ) -> [String] {
        var values: [String: String] = [:]
        for (prop, value) in given {
            values[prop.name] = value
        }
        for outer in scope.forwards[node.id] ?? [] {
            guard let forward = outer.definition.forward, forward.componentID == component.definition.id,
                  let inner = component.props.first(where: { $0.definition.name == forward.propName })
            else { continue }
            values[inner.name] = outer.themedRead
        }
        return component.props.compactMap { prop in values[prop.name].map { "\(prop.name): \($0)" } }
    }
}
