//
//  ComponentDefinition+VariantSet.swift
//  Woodcase
//

public extension ComponentDefinition {
    /// Whether the component is a variants set (``variantSet``).
    var isVariantSet: Bool {
        variantSet != nil
    }

    /// The component a `ref` to `id` names: the one with that id, or the set that has
    /// `id` as one of its variants.
    ///
    /// - Parameters:
    ///   - id: The `ref`'s target.
    ///   - components: The analyzed components.
    /// - Returns: The component, or `nil` when none is named.
    static func named(by id: String, in components: [ComponentDefinition]) -> ComponentDefinition? {
        components.first { $0.id == id || $0.variantSet?.isVariant(id) == true }
    }

    /// A `ref` to this set, or to one of its variants, read as a call.
    ///
    /// - Parameter data: The `ref` payload as written.
    /// - Returns: The reading, or `nil` when this is no set, the `ref` names neither it nor
    ///   a variant of it, or the set draws nothing.
    func variantInstance(of data: PenNode.RefData) -> VariantSetInstance? {
        variantSet?.instance(of: data, setID: id)
    }

    /// This component as an instance draws it: the drawn variant's tree and the props
    /// bound in it, everything else as it is. What ``InstanceOverrides`` judges the
    /// instance's overrides against.
    ///
    /// - Parameter instance: The reading of the instance.
    /// - Returns: A plain component, with no ``variantSet``.
    func drawing(_ instance: VariantSetInstance) -> ComponentDefinition {
        var drawn = self
        drawn.sourceNode = instance.drawn.sourceNode
        drawn.props = instance.drawn.props
        drawn.variantSet = nil
        return drawn
    }
}
