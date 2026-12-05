//
//  PropForward.swift
//  Woodcase
//

/// Where a prop that reaches into a nested instance hands its value: the prop of the
/// nested component it forwards to.
///
/// A `codegen.props` path may walk through a `ref` (`"Buy/Label"`, where `Buy` is an
/// instance of `ActionButton`). The outer prop then has no node of its own to read; the
/// component's body passes it on, `ActionButton(label: buttonLabel)`, and
/// ``PropDefinition/targetNodeID`` is the ID path Pen keys such an override by.
public struct PropForward: Friendly {
    /// Creates a forward.
    public init(refID: String, componentID: String, propName: String, leaf: PenNode) {
        self.refID = refID
        self.componentID = componentID
        self.propName = propName
        self.leaf = leaf
    }

    /// The id of the `ref` node, in the declaring component's own tree, whose call passes the value.
    public var refID: String

    /// The id of the component that `ref` names: the variants set's id for a set.
    public var componentID: String

    /// The name of the nested component's prop the value goes to.
    public var propName: String

    /// The node the chain of refs finally reads, in the innermost component: what an emitter
    /// needs to know the prop's kind.
    public var leaf: PenNode
}
