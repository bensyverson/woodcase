//
//  PenLayoutEngine+Properties.swift
//  Woodcase
//

import Foundation

// MARK: - Declared Sizing

extension PenLayoutEngine {
    /// The sizing this engine lays a node's width out by, defaults included.
    ///
    /// Not the same thing as the node's declared `width`: an absent width is
    /// `fit_content`, a `group` has no width of its own at all — it is always
    /// `fit_content` around its children — and an `auto` text's written width does not
    /// take effect (``PenNode/TextData/laidOutWidth``). Anything reasoning about sizing (``DocumentLinter``
    /// does) asks here rather than reading the property, so there is one answer to
    /// "what does `fill_container` mean on this node" and the layout owns it.
    ///
    /// - Parameter node: The node to ask about.
    /// - Returns: The width sizing the layout pass uses.
    static func widthSizing(of node: PenNode) -> PenSizing {
        extractLayoutProperties(node).widthSizing
    }

    /// The sizing this engine lays a node's height out by, defaults included.
    ///
    /// - Parameter node: The node to ask about.
    /// - Returns: The height sizing the layout pass uses.
    /// - SeeAlso: ``widthSizing(of:)``
    static func heightSizing(of node: PenNode) -> PenSizing {
        extractLayoutProperties(node).heightSizing
    }

    /// The sizing a flex parent counts a node's width by, defaults included: whether the
    /// node is a fill that takes a share of the parent's main axis, and is left out of a
    /// `fit_content` parent's size.
    ///
    /// ``widthSizing(of:)``, but for a text whose growth ignores a written width. Pen 0.3.22
    /// still counts such a text's `fill_container` as a fill — in a 400 row of a fill, an
    /// `auto` text with `fill_container` and a 50, the fill is 175 wide, and a `fit_content`
    /// row leaves the text out — while the text itself is drawn at its own size, 45 wide
    /// (`layout-text-ignored-fill`). Pen's save drops the ignored width, and the share with it.
    ///
    /// - Parameter node: The node to ask about.
    /// - Returns: The width sizing its parent's flex arithmetic counts.
    static func flowWidthSizing(of node: PenNode) -> PenSizing {
        extractLayoutProperties(node).flowWidthSizing
    }

    /// The sizing a flex parent counts a node's height by, defaults included.
    ///
    /// - Parameter node: The node to ask about.
    /// - Returns: The height sizing its parent's flex arithmetic counts.
    /// - SeeAlso: ``flowWidthSizing(of:)``
    static func flowHeightSizing(of node: PenNode) -> PenSizing {
        extractLayoutProperties(node).flowHeightSizing
    }
}

// MARK: - Property Extraction

extension PenLayoutEngine {
    static func extractLayoutProperties(_ node: PenNode) -> NodeLayoutProperties {
        switch node.kind {
        case let .frame(data):
            NodeLayoutProperties(
                widthSizing: data.width ?? .fitContent(fallback: nil),
                heightSizing: data.height ?? .fitContent(fallback: nil),
                flowWidthSizing: data.width ?? .fitContent(fallback: nil),
                flowHeightSizing: data.height ?? .fitContent(fallback: nil),
                layout: data.layout ?? .horizontal,
                gap: data.gap?.literalValue ?? 0,
                padding: data.padding?.resolve() ?? .zero,
                justifyContent: data.justifyContent ?? .start,
                alignItems: data.alignItems ?? .start,
                children: data.children ?? [],
                isContainer: true,
                textInput: nil
            )
        case let .group(data):
            // A group has no layout properties of its own: it is always an
            // absolute container whose children sit at their own explicit x/y.
            NodeLayoutProperties(
                widthSizing: .fitContent(fallback: nil),
                heightSizing: .fitContent(fallback: nil),
                flowWidthSizing: .fitContent(fallback: nil),
                flowHeightSizing: .fitContent(fallback: nil),
                layout: .none,
                gap: 0,
                padding: .zero,
                justifyContent: .start,
                alignItems: .start,
                children: data.children ?? [],
                isContainer: true,
                textInput: nil
            )
        default:
            NodeLayoutProperties(
                widthSizing: extractLeafWidth(node.kind),
                heightSizing: extractLeafHeight(node.kind),
                flowWidthSizing: extractLeafFlowWidth(node.kind),
                flowHeightSizing: extractLeafFlowHeight(node.kind),
                layout: .horizontal,
                gap: 0,
                padding: .zero,
                justifyContent: .start,
                alignItems: .start,
                children: [],
                isContainer: false,
                textInput: extractTextInput(node),
                noteText: noteTextRequest(node),
                noteInsets: PenPostIt.bodyInsets(of: node)
            )
        }
    }

    static func extractTextInput(_ node: PenNode) -> TextMeasurementInput? {
        guard case let .text(data) = node.kind else { return nil }

        return TextMeasurementInput(
            request: PenTextMeasureRequest(
                text: data.content?.literalValue ?? "",
                fontFamily: data.fontFamily?.literalValue,
                fontSize: data.fontSize?.literalValue,
                fontWeight: data.fontWeight?.literalValue,
                fontStyle: data.fontStyle?.literalValue,
                letterSpacing: data.letterSpacing?.literalValue,
                lineHeight: data.lineHeight?.literalValue,
                runs: node.appliedRuns
            ),
            textGrowth: data.textGrowth
        )
    }

    static func extractLeafWidth(_ kind: PenNode.Kind) -> PenSizing {
        switch kind {
        case let .rectangle(d): d.width ?? .fitContent(fallback: nil)
        case let .ellipse(d): d.width ?? .fitContent(fallback: nil)
        case let .text(d): d.laidOutWidth ?? .fitContent(fallback: nil)
        case let .line(d): d.width ?? .fitContent(fallback: nil)
        case let .polygon(d): d.width ?? .fitContent(fallback: nil)
        case let .path(d): d.width ?? .fitContent(fallback: nil)
        case let .icon(d): d.width ?? .fitContent(fallback: nil)
        case let .script(d): d.width ?? .fitContent(fallback: nil)
        case let .browser(d): d.width ?? .fitContent(fallback: nil)
        case let .note(d): PenPostIt.layoutSizing(d.width)
        case let .unknown(_, properties): PenSizing(declared: properties["width"]) ?? .fitContent(fallback: nil)
        default: .fitContent(fallback: nil)
        }
    }

    static func extractLeafHeight(_ kind: PenNode.Kind) -> PenSizing {
        switch kind {
        case let .rectangle(d): d.height ?? .fitContent(fallback: nil)
        case let .ellipse(d): d.height ?? .fitContent(fallback: nil)
        case let .text(d): d.laidOutHeight ?? .fitContent(fallback: nil)
        case let .line(d): d.height ?? .fitContent(fallback: nil)
        case let .polygon(d): d.height ?? .fitContent(fallback: nil)
        case let .path(d): d.height ?? .fitContent(fallback: nil)
        case let .icon(d): d.height ?? .fitContent(fallback: nil)
        case let .script(d): d.height ?? .fitContent(fallback: nil)
        case let .browser(d): d.height ?? .fitContent(fallback: nil)
        case let .note(d): PenPostIt.layoutSizing(d.height)
        case let .unknown(_, properties): PenSizing(declared: properties["height"]) ?? .fitContent(fallback: nil)
        default: .fitContent(fallback: nil)
        }
    }

    /// A leaf's width as its parent counts it (``flowWidthSizing(of:)``): a text's written
    /// width, which its growth may ignore for its own box; any other leaf's own.
    static func extractLeafFlowWidth(_ kind: PenNode.Kind) -> PenSizing {
        guard case let .text(d) = kind else { return extractLeafWidth(kind) }
        return d.width ?? .fitContent(fallback: nil)
    }

    /// A leaf's height as its parent counts it (``flowHeightSizing(of:)``).
    static func extractLeafFlowHeight(_ kind: PenNode.Kind) -> PenSizing {
        guard case let .text(d) = kind else { return extractLeafHeight(kind) }
        return d.height ?? .fitContent(fallback: nil)
    }
}
