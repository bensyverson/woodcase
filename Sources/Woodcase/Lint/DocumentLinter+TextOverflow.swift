//
//  DocumentLinter+TextOverflow.swift
//  Woodcase
//

import Foundation

/// The ``LintCheck/textOverflow`` check.
///
/// A text box whose height cannot grow is the one place in the format where content
/// disappears without a trace. Two halves of the pipeline agree to it: the layout
/// engine skips text measurement entirely for a `fixed-width-height` node
/// (`PenLayoutEngine.layoutLeafNode`), so the box keeps the size the file declares
/// however much text is in it; and the renderer lays the text into a frame of exactly
/// that height (`PenTextRenderer`), where Core Text composes **whole lines** and
/// simply stops when the next one would not fit. The overflow is therefore not clipped
/// — a half-line the reader can see and diagnose — it is absent, and a screenshot of
/// the design looks like a design that says less than it does.
///
/// The check re-measures the settled text at the settled width, with the same
/// ``PenLayoutEngine/defaultTextMeasurer`` the layout used, and reports the difference.
///
/// ## Only height
///
/// Width alone can never overflow, because the renderer wraps at the box width: a
/// `fixed-width` node's text rewraps to fit and pushes the height instead. So there is
/// exactly one question to ask — is the box tall enough for the text at the width it
/// actually has — and both a declared `kind.height` and a `fill_container` height
/// settled by a parent are answered by it. Only a `fixed-width-height` text has a height
/// that holds: any other grows to its lines.
///
/// A zero-width box is skipped: there is no wrap width to measure against, and the
/// answer would be an arbitrarily large number rather than a useful one.
extension DocumentLinter {
    /// A text node in a box shorter than its content needs.
    ///
    /// - Parameters:
    ///   - row: The row the node renders at, for the finding's id, path and settled
    ///     rect.
    ///   - node: The node as it renders — see `Context.resolved(_:)`, so `fontSize`
    ///     and the rest are literals rather than `$variable` references.
    /// - Returns: Zero or one finding. Empty text, a box that fits, a zero-width box
    ///   and a height that sizes to content are all clean.
    static func textOverflow(_ row: TreeRow, node: PenNode) -> [LintFinding] {
        guard case let .text(data) = node.kind,
              let content = data.content?.literalValue, !content.isEmpty,
              let rect = row.rect, rect.width > 0,
              boxCannotGrow(data)
        else { return [] }

        let needed = PenLayoutEngine.defaultTextMeasurer(PenTextMeasureRequest(
            text: content,
            fontFamily: data.fontFamily?.literalValue,
            fontSize: data.fontSize?.literalValue,
            fontWeight: data.fontWeight?.literalValue,
            fontStyle: data.fontStyle?.literalValue,
            letterSpacing: data.letterSpacing?.literalValue,
            lineHeight: data.lineHeight?.literalValue,
            maxWidth: rect.width,
            runs: node.appliedRuns
        )).height

        let overflow = needed - rect.height
        guard overflow > TreeRow.clipTolerance else { return [] }

        let fits = number(needed.rounded(.up))
        // Fixed width grows the text to its lines; the planner drops the height it then ignores.
        let grow = "kind.textGrowth=\(PenTextGrowth.fixedWidth.rawValue)"
        return [LintFinding(
            check: .textOverflow,
            nodeID: row.id,
            path: row.address,
            message: "needs \(fits)pt of height for its text at \(number(rect.width))pt wide, but "
                + "its box is \(number(rect.height))pt tall and cannot grow: \(number(overflow.rounded(.up)))pt "
                + "of text falls outside it. A renderer composes whole lines and drops the ones "
                + "past the bottom edge, so the overflow does not show at all. Run "
                + "`woodcase set <file> \(row.id) kind.height=\(fits)` for a box that fits, or "
                + "`woodcase set <file> \(row.id) \(grow)` to let it grow with its content."
        )]
    }

    /// Whether the node's height is one the text cannot push: only `fixed-width-height`
    /// holds it, and the layout engine skips measurement altogether there, so even a
    /// `fit_content` height stays at whatever it resolves to with nothing measured. An
    /// `auto` or `fixed-width` text's written height does not take effect — the text grows
    /// to its lines (``PenNode/TextData/laidOutHeight``) — so it never overflows.
    ///
    /// - Parameter data: The text node's data.
    /// - Returns: Whether the box height is fixed against its content.
    private static func boxCannotGrow(_ data: PenNode.TextData) -> Bool {
        data.textGrowth == .fixedWidthHeight
    }
}
