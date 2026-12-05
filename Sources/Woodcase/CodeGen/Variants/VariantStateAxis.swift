//
//  VariantStateAxis.swift
//  Woodcase
//

/// The axis of a role's variants set that holds the component's designer-drawn states.
///
/// An axis is the state axis when the set's component has a `codegen.role` and every
/// value after the first is a state name ``RoleStateMapping`` knows for that role. Its
/// variants feed the same ``StateDefinition`` machinery as `{Name}:{state}` siblings, so a
/// generated control reacts by itself. A set has at most one.
public struct VariantStateAxis: Friendly {
    /// Creates a state axis.
    public init(name: String, resting: String, states: [String]) {
        self.name = name
        self.resting = resting
        self.states = states
    }

    /// The axis name as the set declares it (`state`).
    public var name: String

    /// The first value: the resting state, whatever its name.
    public var resting: String

    /// The values after the first, as the set spells them, in the axis's order.
    public var states: [String]
}
