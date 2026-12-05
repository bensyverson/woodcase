//
//  SwiftUIInlinedForwards.swift
//  Woodcase
//

/// The instances a component's body drew as inlined copies although a prop of the
/// component forwards into them (``PropForward``), by the id of their `ref` node: the props
/// that forward there reach nothing.
///
/// A shared reference, like ``SwiftUIThemeReads``, because the node emitter is a value
/// copied into every call. ``SwiftUIComponentScope`` reads it after drawing a body to leave
/// those props out.
final class SwiftUIInlinedForwards {
    /// The `ref` ids noted so far.
    private(set) var refIDs: Set<String> = []

    /// Note that the instance `refID`, which a prop forwards into, was inlined.
    func note(_ refID: String) {
        refIDs.insert(refID)
    }
}
