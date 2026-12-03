//
//  PenPostIt+PaperColor.swift
//  Woodcase
//

import Foundation

public extension PenPostIt {
    /// The color of a note's paper: its `color`, or Pen's default, `#FEE484`
    /// (``Tint/default``), when it has none, one that is no hex color, or a variable not
    /// resolved yet.
    ///
    /// - Parameter node: The note, its variables resolved.
    /// - Returns: The paper color; the default for a node that is not a note.
    static func paperColor(of node: PenNode) -> PenHexColor {
        guard case let .note(data) = node.kind, let written = data.color?.literalValue,
              let color = PenHexColor(written)
        else { return Tint.default.color }
        return color
    }
}
