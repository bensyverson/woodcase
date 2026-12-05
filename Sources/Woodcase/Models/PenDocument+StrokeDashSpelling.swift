//
//  PenDocument+StrokeDashSpelling.swift
//  Woodcase
//

import Foundation

public extension PenDocument {
    /// The document with every dash moved from where Woodcase holds it,
    /// `metadata.woodcase.strokeDash`, to format 2.26's own `strokeDash`, which Pen draws:
    /// on each node of a type that dashes, on each `ref`'s root, in each `descendants`
    /// override and in the nodes a `ref` writes into one (Ben's ruling, 2026-12-02).
    ///
    /// ``PenParser`` applies it to every document it writes, so any write of a file moves
    /// every dash in it; every parse reads the native key back into metadata. The result is
    /// for encoding: ``PenNode/strokeDash`` does not read a node it has spelled. A value
    /// the native key cannot hold, anything but a list of numbers, stays in metadata, as
    /// does a retired `strokeDashOffset`, which is never touched.
    ///
    /// - Returns: The document, spelled; `self` where it holds no dash.
    func spellingStrokeDashes() -> PenDocument {
        // Most documents have no dash to move; find out without rebuilding the tree.
        var pending = allPageChildren
        var anyToSpell = false
        while let node = pending.popLast(), !anyToSpell {
            anyToSpell = node.mayNeedStrokeDashSpelling
            pending += node.kind.inlineChildren
        }
        guard anyToSpell else { return self }
        return mappingPageChildren { children in
            PenTreeRewrite.rewrite(children, context: ()) { node, _ in
                .descend(node.spellingStrokeDash(), ())
            }
        }
    }
}
