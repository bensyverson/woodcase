//
//  RestingVariant.swift
//  Woodcase
//

/// A variant of a set that draws the component at rest, with the states drawn for it.
///
/// A variant is resting when the set has no state axis, or when the variant leaves the
/// state axis out or asks its first value. The variants asking another value of the state
/// axis are the resting variants' states.
public struct RestingVariant: Friendly {
    /// Creates a resting variant.
    public init(
        node: VariantNode, asks: [String: String], states: [StateDefinition], stateNodes: [String: VariantNode]
    ) {
        self.node = node
        self.asks = asks
        self.states = states
        self.stateNodes = stateNodes
    }

    /// The variant itself: its tree and its bound props.
    public var node: VariantNode

    /// The parameter values it asks for, by axis name. An axis it leaves out is a wildcard:
    /// the variant answers every value of it.
    public var asks: [String: String]

    /// The variant's states, as ``ComponentDefinition/states`` are: each state the
    /// designer drew for the same parameter values, diffed against this variant, then the
    /// role's smart defaults for the rest. Empty without a role.
    public var states: [StateDefinition]

    /// The designer-drawn state variants, by lowercased state name: the whole variant a
    /// ``StateDefinition/variantNode`` holds, with its bound props.
    public var stateNodes: [String: VariantNode]
}
