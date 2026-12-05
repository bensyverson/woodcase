//
//  ReactEmitter+TextPaint.swift
//  Woodcase
//

extension ReactEmitter {
    /// The declarations that paint a text node's glyphs.
    ///
    /// A lone solid color is `color`, as it always was. Anything more is painted the way
    /// Pen paints it (`project/2026-09-26-text-and-stroke-fills.md`, findings 1 and 6):
    /// every enabled fill is a background layer laid out over the text's own box, top fill
    /// first, shown only through the glyphs by `background-clip: text` with the glyph fill
    /// made transparent. A stack keeps each layer's blend mode as `background-blend-mode`;
    /// a lone fill's blend mode is left out, since a paint blends only with the paints
    /// beneath it on its node (Ben's reading-1 ruling, 2026-10-20) and a lone one has none.
    /// Auto-width text is sized to its content so that the box the paint spans is the
    /// text's, not its container's.
    ///
    /// No enabled paint — or only paint the emitter cannot draw, a shader — writes a
    /// transparent color, since an element with none inherits the page's black and Pen
    /// draws such a text as nothing. A solid is written by ``glyphColor(_:)``.
    ///
    /// - Parameters:
    ///   - data: The text node.
    ///   - ctx: The emission context, for a themed mesh.
    static func textPaintStyles(_ data: PenNode.TextData, ctx: EmitContext) -> [(String, String)] {
        switch PaintRoute(data.fills) {
        case .none:
            return [("color", "\"\(noGlyphPaint)\"")]
        case let .solid(color, _):
            return [("color", "\"\(glyphColor(color))\"")]
        case let .painted(fills):
            let layers = paintLayers(
                fills, outsets: EdgeLengths(all: .zero), box: FillBox(width: data.laidOutWidth, height: data.laidOutHeight), ctx: ctx
            )
            guard !layers.isEmpty else { return [("color", "\"\(noGlyphPaint)\"")] }
            var styles = paintLayerDeclarations(layers, withOrigin: false)
            styles.append(contentsOf: [
                ("backgroundClip", "\"text\""),
                ("WebkitBackgroundClip", "\"text\""),
                ("WebkitTextFillColor", "\"transparent\""),
                ("color", "\"transparent\""),
            ])
            if (data.textGrowth ?? .auto) == .auto {
                styles.append(("width", "\"fit-content\""))
            }
            return styles
        }
    }

    /// The CSS color that draws a text's or an icon's glyphs as nothing.
    static let noGlyphPaint = "transparent"

    /// The CSS color for glyphs painted `color`: a literal as written, a variable as its
    /// custom property — except a literal that is not a color, which Pen paints black and
    /// so is `#000000` (CSS would drop it and inherit, and an SVG `stroke` would draw
    /// nothing).
    static func glyphColor(_ color: PenValue<String>) -> String {
        if case let .literal(value) = color, PenHexColor(value) == nil {
            return "#000000"
        }
        return cssColorReference(color)
    }

    /// The one CSS color for glyphs painted `fills`, where only a color can be written (a
    /// state's color; an icon paints more, by ``iconPaint(_:family:nodeID:ctx:)``):
    /// ``noGlyphPaint`` when nothing is enabled, else the topmost enabled solid by
    /// `glyphColor(_:)`. `nil` when every enabled fill is paint a color cannot carry (a
    /// gradient, an image).
    static func glyphColor(_ fills: PenFills?) -> String? {
        let enabled = fills?.all.filter(\.isEnabled) ?? []
        guard !enabled.isEmpty else { return noGlyphPaint }
        return enabled.last { $0.solidColor != nil }?.solidColor.map(glyphColor)
    }
}
