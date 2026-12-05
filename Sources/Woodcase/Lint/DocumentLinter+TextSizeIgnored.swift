//
//  DocumentLinter+TextSizeIgnored.swift
//  Woodcase
//

import Foundation

/// The ``LintCheck/textSizeIgnored`` check.
///
/// Pen's schema says a text's `textGrowth` is "required before width/height take effect":
/// an `auto` text — the growth written as `auto`, or absent — is set at its own size, one
/// line per paragraph, whatever `width` and `height` it writes, and a `fixed-width` text
/// grows to its lines whatever `height` it writes (``PenNode/TextData/ignoredSizes``,
/// Ben's ruling of 2026-12-05). Woodcase lays it out the same way, so the size is not a bug
/// in the drawing; it is a value that reads as if it did something. Pen drops it when it
/// saves the file. The finding names each size that does not take effect, the growth that
/// makes it, and the write that drops it.
///
/// An instance's override that writes such a size onto a text inside it is reported on the
/// instance's row, against the text inside it, with an `override` remedy, as `spans-stale`
/// reports an override's spans. A row inside an instance (`tree --expand`) is skipped: the
/// component's own row, or the instance's, reports what it stores.
extension DocumentLinter {
    /// An `auto` or `fixed-width` text that writes a size which does not take effect; on an
    /// instance's row, each such text inside it whose override writes one.
    ///
    /// - Parameters:
    ///   - row: The row, for the finding's id and path.
    ///   - node: The node as it renders, its variables resolved.
    ///   - context: The lint context, for an instance's stored overrides and their texts as
    ///     they render.
    /// - Returns: The findings.
    static func textSizeIgnored(_ row: TreeRow, node: PenNode, in context: Context) -> [LintFinding] {
        guard !row.id.contains(NodeAddress.separator) else { return [] }
        var found = textSizeIgnoredMessage(node, id: row.id, remedy: .set).map { [finding(.textSizeIgnored, row, $0)] } ?? []
        guard let instance = context.authored(row), case let .ref(data) = instance.kind else { return found }
        for key in (data.descendants ?? [:]).keys.sorted() {
            let stored = sizesWritten(by: data.descendants?[key])
            guard !stored.isEmpty else { continue }
            // A key Pen drops names no node, and is `override-target-not-found`'s to report.
            guard let path = context.document.descendantPath(forPenKey: key, ofInstance: row.id) else { continue }
            let id = "\(row.id)\(NodeAddress.separator)\(path)"
            guard let shown = context.settled.nodes[id],
                  let message = textSizeIgnoredMessage(shown, id: id, remedy: .override, among: stored)
            else { continue }
            let name = shown.common.name ?? path
            found.append(LintFinding(
                check: .textSizeIgnored, nodeID: id, path: "\(row.address)\(NodeAddress.separator)\(name)", message: message
            ))
        }
        return found
    }

    /// The ``LintCheck/textSizeIgnored`` finding for one stored node, or `nil` when it is not
    /// a text, or writes no size its growth ignores.
    ///
    /// A `set` that writes a width or a height reports this, in exactly the form `lint`
    /// prints, so the two are recognizably one fact.
    ///
    /// - Parameters:
    ///   - nodeID: The node's id, as stored.
    ///   - document: The document.
    /// - Returns: The finding, or `nil`.
    public static func textSizeIgnoredFinding(nodeID: String, in document: EditableDocument) -> LintFinding? {
        guard let node = document.node(id: nodeID), let message = textSizeIgnoredMessage(node, id: nodeID, remedy: .set)
        else { return nil }
        return LintFinding(check: .textSizeIgnored, nodeID: nodeID, path: document.namePath(of: nodeID), message: message)
    }

    /// The ``LintCheck/textSizeIgnored`` finding for a text inside an instance, as the
    /// instance shows it, or `nil` when it writes no size its growth ignores.
    ///
    /// An `override` that writes a width or a height reports this, as a `set` reports
    /// ``textSizeIgnoredFinding(nodeID:in:)``.
    ///
    /// - Parameters:
    ///   - refID: The instance's `ref` node.
    ///   - descendantKey: The text's expansion path below the instance, or its key in the
    ///     instance's `descendants`.
    ///   - document: The document.
    /// - Returns: The finding, or `nil`.
    public static func textSizeIgnoredFinding(
        instance refID: String, descendantKey: String, in document: EditableDocument
    ) -> LintFinding? {
        let key = document.penKey(forDescendantPath: descendantKey, ofInstance: refID)
        let path = document.descendantPath(forPenKey: key, ofInstance: refID) ?? descendantKey
        guard case let .ref(data)? = document.node(id: refID)?.kind,
              let shown = EditPlanner.PlacedNode(descendant: path, ofInstance: refID, in: document)?.node
        else { return nil }
        let id = "\(refID)\(NodeAddress.separator)\(path)"
        let stored = sizesWritten(by: data.descendants?[key])
        guard let message = textSizeIgnoredMessage(shown, id: id, remedy: .override, among: stored) else { return nil }
        return LintFinding(
            check: .textSizeIgnored, nodeID: id, path: document.namePath(ofDescendant: path, in: refID), message: message
        )
    }

    /// The axes a `descendants` entry writes a size on. An instance's finding names only
    /// these: a size the component itself writes is the component's row's to report, and an
    /// override's `--unset` could not drop it.
    private static func sizesWritten(by override: PenDescendantOverride?) -> Set<PenNode.TextData.SizeAxis> {
        override.map { Set(PenNode.TextData.SizeAxis.written(by: $0.properties.keys)) } ?? []
    }

    /// Which write the finding's remedy names: a node's own `set`, or an instance's `override`.
    private enum SizeRemedy {
        case set, override
    }

    /// What the finding says about a node, or `nil` when no size it writes is ignored.
    ///
    /// - Parameter among: The axes to name, when only some are the write's (an override's
    ///   own sizes); `nil` names every ignored size.
    private static func textSizeIgnoredMessage(
        _ node: PenNode, id: String, remedy: SizeRemedy, among: Set<PenNode.TextData.SizeAxis>? = nil
    ) -> String? {
        guard case let .text(data) = node.kind else { return nil }
        let axes = data.ignoredSizes.filter { among?.contains($0) ?? true }
        guard !axes.isEmpty else { return nil }

        let written = axes.map { axis in
            "kind.\(axis.rawValue)=\(sizingText(axis == .width ? data.width : data.height))"
        }
        let does = axes.count > 1 ? "do" : "does"
        let wraps = data.wrapsAtWidth
        let growth = switch data.textGrowth {
        case nil: "it has no kind.textGrowth, which is auto"
        case let named?: "its kind.textGrowth is \(named.rawValue)"
        }
        let sets = wraps
            ? "Pen wraps the text at its width and grows it to its lines"
            : "Pen sets the text at its own size, one line per paragraph"
        let it = axes.count > 1 ? "them" : "it"

        // `set` writes property paths; an override writes the raw keys its merge reads.
        let (verb, prefix) = remedy == .set ? ("set", "kind.") : ("override", "")
        let write = { (values: String) in "`woodcase \(verb) <file> \(id) \(values)`" }
        let fixed = "\(prefix)textGrowth=\(PenTextGrowth.fixedWidth.rawValue)"
        let boxed = "\(prefix)textGrowth=\(PenTextGrowth.fixedWidthHeight.rawValue)"
        let take = switch (axes.contains(.width), axes.contains(.height)) {
        case (true, false): "\(write(fixed)) to wrap it at that width"
        case (true, true): "\(write(fixed)) to wrap it at that width, \(write(boxed)) to hold it to both"
        default: wraps
            ? "\(write(boxed)) to hold it to that height"
            : "\(write("\(boxed) \(prefix)width=<value>")) to hold it to a box"
        }
        let drop = switch remedy {
        case .set: write(axes.map { "kind.\($0.rawValue)=null" }.joined(separator: " "))
        case .override: "`woodcase override <file> \(id) \(axes.map { "--unset \($0.rawValue)" }.joined(separator: " "))`"
        }
        // An ignored fill is ignored for the text's own box only (`layout-text-ignored-fill`).
        let fills = axes.filter { data.ignoredFills.contains($0) }.map { axis in
            "kind.\(axis.rawValue)=\(sizingText(axis == .width ? data.width : data.height))"
        }
        let counted = fills.isEmpty ? "" : "Its parent still counts \(fills.joined(separator: " and ")) as a fill, "
            + "taking a fill's share from the text's siblings and leaving the text out of a fit_content size. "
        return "\(written.joined(separator: " and ")) \(does) not take effect: \(growth), so \(sets). "
            + counted + "Run \(take), or \(drop) to drop \(it)."
    }

    /// A size as the file writes it: `60`, `fill_container`, `fit_content(40)`, `$var`.
    private static func sizingText(_ sizing: PenSizing?) -> String {
        switch sizing {
        case let .fixed(value)?: number(value)
        case let .fitContent(fallback)?: fallback.map { "fit_content(\(number($0)))" } ?? "fit_content"
        case let .fillContainer(fallback)?: fallback.map { "fill_container(\(number($0)))" } ?? "fill_container"
        case let .variable(name)?: "$\(name)"
        case nil: "fit_content"
        }
    }
}
