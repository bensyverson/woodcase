//
//  SwiftUIEmitter+VariantSets.swift
//  Woodcase
//

extension SwiftUIEmitter {
    /// THE GATE: the components this emitter writes. It does not emit variants sets yet, so
    /// it leaves each out (``ComponentDefinition/isVariantSet``) and draws an instance of
    /// one inlined, as it always has. To opt in, make the body `components`, and the
    /// selection below `selection`.
    ///
    /// - Parameter components: The analyzed components.
    /// - Returns: The components to emit.
    static func emittable(_ components: [ComponentDefinition]) -> [ComponentDefinition] {
        components.filter { !$0.isVariantSet }
    }

    /// The gate for a selection of definitions (``emittable(_:)``): a set asked for is drawn
    /// as a view of its node.
    ///
    /// - Parameter selection: The definitions asked for.
    /// - Returns: The selection to emit.
    static func emittable(_ selection: DefinitionSelection) -> DefinitionSelection {
        selection.droppingVariantSets()
    }
}
