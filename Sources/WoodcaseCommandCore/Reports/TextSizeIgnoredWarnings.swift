//
//  TextSizeIgnoredWarnings.swift
//  WoodcaseCommandCore
//

import Foundation
import Woodcase

/// The warning a `set` or an `override` prints when it writes a size a text's growth
/// ignores.
///
/// Pen sets an auto text — `textGrowth` absent or `auto` — at its own size, one line per
/// paragraph, whatever `width` and `height` it writes, and grows a `fixed-width` text to
/// its lines whatever `height` it writes (Ben's ruling, 2026-12-05). A write
/// that sets one is applied as asked, and never changes the growth on its own; it says, one
/// line on standard error in exactly the form `lint` prints the `text-size-ignored`
/// finding, that the size will not take effect and which growth makes it. Only a write
/// that names a width or a height says so; a size written earlier is `lint`'s business.
enum TextSizeIgnoredWarnings {
    /// The warning line for a node a `set` wrote a size onto, if that size does not take
    /// effect.
    ///
    /// - Parameters:
    ///   - nodeID: The node the write targeted.
    ///   - keys: The keys the write set, by property path or raw key.
    ///   - document: The document after the write.
    /// - Returns: One line, or none.
    static func lines(for nodeID: String, writing keys: some Sequence<String>, in document: EditableDocument) -> [String] {
        guard !PenNode.TextData.SizeAxis.written(by: keys).isEmpty,
              let finding = DocumentLinter.textSizeIgnoredFinding(nodeID: nodeID, in: document)
        else { return [] }
        return [RootOverlapWarnings.line(of: finding)]
    }

    /// The warning line for a text inside an instance an `override` wrote a size onto, if
    /// that size does not take effect.
    ///
    /// - Parameters:
    ///   - target: Where the override was written; only a text inside an instance has any.
    ///   - keys: The raw keys the override set.
    ///   - document: The document after the write.
    /// - Returns: One line, or none.
    static func lines(
        overriding target: ResolvedNodeAddress, writing keys: some Sequence<String>, in document: EditableDocument
    ) -> [String] {
        guard !PenNode.TextData.SizeAxis.written(by: keys).isEmpty,
              case let .instanceDescendant(refID, key) = target,
              let finding = DocumentLinter.textSizeIgnoredFinding(instance: refID, descendantKey: key, in: document)
        else { return [] }
        return [RootOverlapWarnings.line(of: finding)]
    }
}
