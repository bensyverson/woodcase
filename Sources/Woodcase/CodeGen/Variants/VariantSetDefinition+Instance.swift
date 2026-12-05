//
//  VariantSetDefinition+Instance.swift
//  Woodcase
//

extension VariantSetDefinition {
    /// A `ref` to the set, or to one of its variants, read as a call.
    ///
    /// Pen reads a ref to a variant as a ref to the set asking that variant's values, in
    /// place of any `variant` it wrote.
    ///
    /// - Parameters:
    ///   - data: The `ref` payload as written.
    ///   - setID: The set's id.
    /// - Returns: The reading, or `nil` when the `ref` names neither the set nor a variant
    ///   of it, or the set draws nothing.
    func instance(of data: PenNode.RefData, setID: String) -> VariantSetInstance? {
        let requested: [String: String]?
        if data.ref == setID {
            requested = data.variant
        } else if let member = matcher.members.first(where: { $0.id == data.ref }) {
            requested = member.values
        } else {
            return nil
        }
        guard let drawnID = matcher.variant(asking: requested), let drawn = members.first(where: { $0.id == drawnID }) else {
            return nil
        }

        var arguments: [String: String] = [:]
        for parameter in parameters {
            if let value = requested?[parameter.name], parameter.values.contains(value), value != parameter.defaultValue {
                arguments[parameter.name] = value
            }
        }
        var pinned: String?
        var resting = requested ?? [:]
        if let stateAxis {
            resting[stateAxis.name] = nil
            if let value = requested?[stateAxis.name], stateAxis.states.contains(value) {
                pinned = value.lowercased()
            }
        }
        guard let restingID = matcher.variant(asking: resting) else { return nil }
        let callDraws: Bool = if let pinned {
            variants.first { $0.node.id == restingID }?.stateNodes[pinned]?.id == drawn.id
        } else {
            drawn.id == restingID && variants.contains { $0.node.id == restingID }
        }
        return VariantSetInstance(
            arguments: arguments, pinnedState: pinned, drawn: drawn, restingVariantID: restingID, callDrawsDrawn: callDraws
        )
    }
}
