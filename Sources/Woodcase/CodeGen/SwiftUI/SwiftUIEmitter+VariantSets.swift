//
//  SwiftUIEmitter+VariantSets.swift
//  Woodcase
//

extension SwiftUIEmitter {
    /// The trees a set of components draws, in which images, icons and fonts are found: a
    /// plain component's own, and every variant of a variants set (a set node's children are
    /// not among its own tree).
    ///
    /// - Parameter components: The components to emit.
    /// - Returns: The trees, in component order.
    static func drawnTrees(of components: [ComponentDefinition]) -> [PenNode] {
        components.flatMap { component in
            component.variantSet.map { $0.members.map(\.sourceNode) } ?? [component.sourceNode]
        }
    }
}
