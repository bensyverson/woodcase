//
//  VariantSetInstance.swift
//  Woodcase
//

/// A `ref` to a variants set, or to one of its variants, read as a call.
///
/// The `ref` asks for axis values; Pen draws the variant they match (``drawn``). A call
/// to the set's component draws what its arguments say: ``arguments`` for the parameter
/// axes that differ from the default, and ``pinnedState`` for a state the instance asks.
/// The instance's overrides are judged against ``drawn``, which carries the props bound in
/// its own tree.
public struct VariantSetInstance: Friendly {
    /// Creates an instance reading.
    public init(
        arguments: [String: String], pinnedState: String?, drawn: VariantNode,
        restingVariantID: String, callDrawsDrawn: Bool
    ) {
        self.arguments = arguments
        self.pinnedState = pinnedState
        self.drawn = drawn
        self.restingVariantID = restingVariantID
        self.callDrawsDrawn = callDrawsDrawn
    }

    /// The parameter axes whose requested value differs from the default, by axis name.
    public var arguments: [String: String]

    /// The lowercased name of the state the instance asks, when it asks one other than the
    /// resting state; matches ``StateDefinition/name``.
    public var pinnedState: String?

    /// The variant Pen draws for the instance.
    public var drawn: VariantNode

    /// The resting variant a call with ``arguments`` dispatches to.
    public var restingVariantID: String

    /// Whether a call with ``arguments`` and ``pinnedState`` draws ``drawn``. `false` when
    /// the instance asks a state the designer did not draw for those parameter values, or
    /// one Pen answers with another variant: the call would draw the smart default, and an
    /// emitter should inline.
    public var callDrawsDrawn: Bool
}
