//
//  VariantNode.swift
//  Woodcase
//

/// One variant of a set as code generation reads it: its tree, the axis values it asks
/// for, and the component's props bound in that tree.
public struct VariantNode: Friendly {
    /// Creates a variant.
    public init(id: String, name: String?, sourceNode: PenNode, asks: [String: String], props: [PropDefinition]) {
        self.id = id
        self.name = name
        self.sourceNode = sourceNode
        self.asks = asks
        self.props = props
    }

    /// The variant node's id.
    public var id: String

    /// The variant node's name.
    public var name: String?

    /// The variant's whole tree: what an instance of it draws.
    public var sourceNode: PenNode

    /// The axis values it asks for, every declared axis (the state axis too). An axis it
    /// leaves out matches any value.
    public var asks: [String: String]

    /// The component's props bound in this variant's tree by name path: each has this
    /// tree's node as its ``PropDefinition/targetNodeID``. A prop whose path does not
    /// resolve here is missing, so an override of it is not carried by a call.
    public var props: [PropDefinition]
}
