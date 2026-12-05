//
//  VariantSetDefinition.swift
//  Woodcase
//

/// A Pen 2.0 variants set read as one component, target-neutrally.
///
/// ``ComponentAnalyzer`` yields one ``ComponentDefinition`` per set; this is what it adds
/// (``ComponentDefinition/variantSet``). The component's own `sourceNode` is the set node,
/// its ``ComponentDefinition/props`` the props typed from the first variant that resolves
/// each, and its ``ComponentDefinition/states`` empty: a state belongs to a resting
/// variant (``RestingVariant/states``).
///
/// An emitter draws the set by dispatching on the parameter values to one of ``variants``,
/// in order: the first whose ``RestingVariant/asks`` the request meets, and the first
/// variant when none does (`project/2026-12-04-variant-set-codegen.md`, decision 4).
public struct VariantSetDefinition: Friendly {
    /// The parameter axes, each with its values and default: every axis of the set but the
    /// state axis.
    ///
    /// A `.pen` file's axis map is a JSON object, which the model keeps unordered, so the
    /// order here is the axes' names sorted.
    public var parameters: [VariantParameter]

    /// The state axis, when the set's role makes one; `nil` otherwise.
    public var stateAxis: VariantStateAxis?

    /// The resting variants in dispatch order (document order), without the variants no
    /// request can reach.
    public var variants: [RestingVariant]

    /// Every variant that can be drawn, resting or state, in document order.
    public var members: [VariantNode]

    /// What was left out or read differently: a shadowed variant, a prop whose path
    /// resolves in no variant, a second state axis, siblings named like the set.
    public var problems: [VariantSetProblem]

    /// Pen's matching over the set's axes and variants.
    var matcher: ComponentVariantSet

    /// Creates a set definition.
    init(
        parameters: [VariantParameter], stateAxis: VariantStateAxis?, variants: [RestingVariant],
        members: [VariantNode], problems: [VariantSetProblem], matcher: ComponentVariantSet
    ) {
        self.parameters = parameters
        self.stateAxis = stateAxis
        self.variants = variants
        self.members = members
        self.problems = problems
        self.matcher = matcher
    }

    /// Whether `id` is a variant of the set, drawn or not.
    ///
    /// - Parameter id: A node id.
    /// - Returns: `true` for a variant, which a `ref` reads as the set with its values.
    public func isVariant(_ id: String) -> Bool {
        matcher.members.contains { $0.id == id }
    }
}
