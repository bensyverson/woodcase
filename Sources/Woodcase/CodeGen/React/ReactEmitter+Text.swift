//
//  ReactEmitter+Text.swift
//  Woodcase
//

extension ReactEmitter {
    // MARK: - Text

    static func emitText(
        _ node: PenNode,
        data: PenNode.TextData,
        component: ComponentDefinition,
        indent: Int,
        ctx: EmitContext,
        isRoot: Bool,
        parentLayout: PenLayoutDirection? = nil
    ) {
        let pad = String(repeating: " ", count: indent)

        // Build style
        var styles: [(String, String)] = []

        // Fill: a color, or paint clipped to the glyphs
        styles.append(contentsOf: textPaintStyles(data, ctx: ctx))

        // Font
        if let fontFamily = data.fontFamily {
            styles.append(("fontFamily", emitFontFamily(fontFamily)))
        }
        if let fontSize = data.fontSize {
            styles.append(("fontSize", emitPenValue(fontSize)))
        }
        if let fontWeight = data.fontWeight {
            styles.append(("fontWeight", emitFontWeight(fontWeight)))
        }
        if let fontStyle = data.fontStyle {
            styles.append(("fontStyle", emitPenValue(fontStyle)))
        }
        if let letterSpacing = data.letterSpacing {
            styles.append(("letterSpacing", emitPenValue(letterSpacing)))
        }
        // Line height, optical size, wrapping and vertical alignment, as Pen sets lines
        styles.append(contentsOf: textLayoutStyles(data, theme: ctx.theme))

        // Text alignment
        if let textAlign = data.textAlign {
            styles.append(("textAlign", "\"\(textAlign.rawValue)\""))
        }

        // Text decorations
        var decorations: [String] = []
        if case .literal(true) = data.underline {
            decorations.append("underline")
        }
        if case .literal(true) = data.strikethrough {
            decorations.append("line-through")
        }
        if !decorations.isEmpty {
            styles.append(("textDecoration", "\"\(decorations.joined(separator: " "))\""))
        }

        // Width/height from textGrowth
        if let textGrowth = data.textGrowth, textGrowth == .fixedWidth || textGrowth == .fixedWidthHeight {
            if let width = data.width, let cssWidth = emitSizing(width) {
                styles.append(("width", cssWidth))
            }
            styles.append(("overflowWrap", "\"break-word\""))
        }
        if let textGrowth = data.textGrowth, textGrowth == .fixedWidthHeight, let height = data.height, let cssHeight = emitSizing(height) {
            styles.append(("height", cssHeight))
        }

        // A fill its growth ignores still takes its share of the row or column
        styles.append(contentsOf: ignoredFillShare(
            data, isRoot: isRoot, placement: ctx.placement(for: node.common), parentLayout: parentLayout
        ))

        // Flex-shrink for fixed-size children
        styles.append(contentsOf: emitFlexShrink(
            node, isRoot: isRoot,
            hasFixedWidth: data.laidOutWidth?.fixedValue != nil,
            hasFixedHeight: data.laidOutHeight?.fixedValue != nil,
            parentLayout: parentLayout
        ))

        // Common: transforms, opacity, enabled, blendMode
        styles.append(contentsOf: emitCommonStyles(node.common, blendMode: node.blendMode, pivot: ctx.transformPivot(for: node.common)))
        styles.append(contentsOf: turnedSlotStyles(node, width: data.laidOutWidth, height: data.laidOutHeight, isRoot: isRoot, ctx: ctx))

        // Shadows cast by the glyphs, and layer blur
        let painted = styles.contains { $0.0 == "backgroundClip" }
        styles.append(contentsOf: textEffectStyles(data.effects, painted: painted))

        // var() substitution for state-affected properties
        substituteStateVars(&styles, pivot: ctx.transformPivot(for: node.common), ctx: ctx)

        // Check if this text is a prop target
        let propForNode = component.props.first { prop in
            let pathSegments = prop.path.split(separator: "/")
            return pathSegments.last.map(String.init) == node.common.name
        }

        // Determine element tag
        let tag: String = data.href != nil ? "a" : "p"
        let hrefAttr = if let href = data.href {
            " href=\"\(href)\""
        } else {
            ""
        }

        // Empty text: reserve space matching font metrics
        let textContent = extractTextContent(data, theme: ctx.theme) ?? ""
        if textContent.trimmingCharacters(in: .whitespaces).isEmpty {
            let fontSize = data.fontSize?.literalValue ?? PenTextMeasurer.defaultFontSize
            let pitch: Double? = if let lineHeight = data.lineHeight {
                lineHeight.literalValue.map { fontSize * $0 }
            } else {
                naturalLinePitch(data, theme: ctx.theme)
            }
            // With neither, the `&nbsp;` below holds the browser's own line.
            if let pitch {
                styles.append(("minHeight", "\(Int(pitch))"))
            }
        }

        let rawContent: String = if let prop = propForNode {
            "{\(prop.name)}"
        } else {
            jsxTextChild(textContent)
        }
        // Use &nbsp; for empty content to prevent HTML whitespace collapse
        let content = rawContent.trimmingCharacters(in: .whitespaces).isEmpty && propForNode == nil
            ? "&nbsp;"
            : rawContent

        if styles.isEmpty {
            ctx.lines.append("\(pad)<\(tag)\(hrefAttr)>")
            ctx.lines.append("\(pad)  \(content)")
            ctx.lines.append("\(pad)</\(tag)>")
        } else {
            ctx.lines.append("\(pad)<\(tag)\(hrefAttr)")
            ctx.lines.append("\(pad)  style={{")
            for (key, value) in styles {
                ctx.lines.append("\(pad)    \(key): \(value),")
            }
            ctx.lines.append("\(pad)  }}")
            ctx.lines.append("\(pad)>")
            ctx.lines.append("\(pad)  \(content)")
            ctx.lines.append("\(pad)</\(tag)>")
        }
    }

    // MARK: - Ignored Fill

    /// The share of its row or column a text takes for a `fill_container` its growth
    /// ignores (``PenNode/TextData/ignoredFills``): `100%` on the parent's main axis, as a
    /// filling sibling writes it, so the siblings get the share Pen gives them.
    ///
    /// Pen draws the text at its own size at the start of its share; a left-aligned,
    /// top-aligned text's glyphs land there in the share's box too. Pen then leaves the
    /// rest of the share empty after its last child, where CSS places the next sibling
    /// after the whole share. Across the parent the fill only leaves the text out of a
    /// `fit_content` parent's size, which CSS's intrinsic sizing cannot say, so nothing is
    /// written there.
    private static func ignoredFillShare(
        _ data: PenNode.TextData, isRoot: Bool, placement: ChildPlacement, parentLayout: PenLayoutDirection?
    ) -> [(String, String)] {
        guard !isRoot, placement == .flow else { return [] }
        // An unwritten layout is Pen's default row, which Pen's save leaves unwritten.
        let main: PenNode.TextData.SizeAxis? = switch parentLayout {
        case .horizontal?, nil: .width
        case .vertical?: .height
        case .some(.none): nil
        }
        guard let main, data.ignoredFills.contains(main) else { return [] }
        return [(main.rawValue, "\"100%\"")]
    }

    // MARK: - Text Content

    /// The literal text of a text node, or nil when the content is absent or reads a
    /// variable of `theme`.
    ///
    /// A `$name` no variable of the document has is the literal it almost certainly was
    /// (`$9`, a price), as the resolver and the SwiftUI emitter read it.
    static func extractTextContent(_ data: PenNode.TextData, theme: ThemeManifest) -> String? {
        switch data.content {
        case let .literal(text)?:
            text
        case let .variable(name)? where !theme.variables.contains { $0.name == name }:
            "$" + name
        case .variable?, nil:
            nil
        }
    }
}
