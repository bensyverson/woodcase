//
//  SchemaHelp+Variants.swift
//  WoodcaseCommandCore
//

import Woodcase

extension SchemaHelp {
    /// How a type takes part in variants, which no property table says: the axes and
    /// values live in `common.reusable`, shared by every node.
    ///
    /// - Parameter type: The node type.
    /// - Returns: The section, or `nil` for a type variants say nothing about.
    static func variantsNote(for type: PenNode.NodeType) -> String? {
        switch type {
        case .variants:
            """
            VARIANTS — a set's common.reusable lists its axes, {axis: [value, …]}, the first
            value of each the default. Its variants are the reusable nodes under it, whose
            common.reusable is {axis: value} (an axis left out matches any value) or true.
              woodcase add f.pen document -F set.json --as ana      # {"type":"variants","name":"Button",
                  "reusable":{"size":["small","large"]},"children":[{"type":"frame","name":"Small",
                  "reusable":{"size":"small"}},…]}
              woodcase add f.pen Button -F variant.json --as ana    # one more variant
              woodcase set f.pen Button 'common.reusable={"size":["small","large","huge"]}' --as ana
              woodcase components f.pen                             # sets, axes and variants
            A value a set does not declare is refused: declare it on the set first.
            """
        case .ref:
            """
            VARIANTS — kind.variant picks a variant of a set the ref names, {axis: value}; an
            axis left out takes its first value. A write replaces the whole map; null clears it.
              woodcase set f.pen Primary 'kind.variant={"size":"large","tone":"blue"}' --as ana
            Inside an instance, `override f.pen Card/Button 'variant={"size":"large"}'`.
            """
        default:
            nil
        }
    }
}
