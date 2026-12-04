//
//  EditableDocument+VariantPlacement.swift
//  Woodcase
//

import Foundation

extension EditableDocument {
    /// What a variants set's layout reads from the document: its variables and theme
    /// axes, imported ones included, and its declared fonts.
    ///
    /// - Parameter theme: Theme axes pinned over the default.
    /// - Returns: The tables.
    func placementTables(theme: [String: String] = [:]) -> VariantPlacement.Tables {
        let definitions = importedDefinitions
        return VariantPlacement.Tables(
            variables: (variables ?? [:]).merging(definitions.variables) { own, _ in own },
            themes: (themes ?? [:]).merging(definitions.themes) { own, _ in own },
            theme: theme,
            fonts: fonts
        )
    }

    /// Places this document's instances of variants sets that write no position, with
    /// the document's fonts registered before a set is measured.
    ///
    /// - Parameter theme: Theme axes pinned over the default.
    /// - Returns: A placement for one expansion.
    func variantPlacement(theme: [String: String] = [:]) -> VariantPlacement {
        VariantPlacement(
            tables: placementTables(theme: theme),
            prepareFonts: { self.registerFonts(forSettling: $0) },
            contexts: { self.variantContext(ofSet: $0) }
        )
    }

    /// The top-level node a set sits in, with its whole subtree: what its variants are
    /// laid out within.
    ///
    /// - Parameter setID: The set.
    /// - Returns: The node, or `nil` when the set is top-level itself or not in the
    ///   document (an imported one).
    func variantContext(ofSet setID: String) -> PenNode? {
        guard let top = variantContextRootID(ofSet: setID) else { return nil }
        return try? materializeSubtree(rootID: top)
    }

    /// A cache for one expansion against the document's components.
    ///
    /// - Parameter theme: Theme axes pinned over the default.
    /// - Returns: The cache, placing unpositioned instances of variants sets.
    func resolverCache(theme: [String: String] = [:]) -> PenRefExpander.ResolverCache {
        PenRefExpander.ResolverCache(loops: componentLoopIndex, placement: variantPlacement(theme: theme))
    }
}
