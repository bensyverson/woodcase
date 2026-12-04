//
//  SwiftUICatalogTextStyle.swift
//  Woodcase
//

/// One text style a document sets — family, size, weight and slant — as the catalog's type
/// section shows it: a line set in it by `PenCatalogTypeSpecimen`, which captions it from
/// the same values.
///
/// A family or size that names a variable is a case of the theme's token enum, read through
/// the theme, so the specimen moves with the catalog's theme picker as the views' text does.
struct SwiftUICatalogTextStyle: Friendly {
    /// The family as a `PenCatalogReading`: a string literal (`"Inter"`) or the read of a
    /// token (`.init(PenTheme.StringToken.fontPrimary, in: theme)`), or `nil` for the system
    /// font.
    var family: String?

    /// The size as a `PenCatalogReading`: `14` or `.init(PenTheme.NumberToken.fontSizeBody,
    /// in: theme)`.
    var size: String

    /// The CSS weight: 400 regular, 700 bold.
    var weight: Double

    /// Whether the style is italic.
    var italic: Bool

    /// The size in points under the default theme, which orders the ramp.
    var points: Double

    /// The specimen's arguments, writing only what differs from the support view's defaults.
    var arguments: String {
        var arguments = family.map { ["family: \($0)"] } ?? []
        arguments.append("size: \(size)")
        if weight != 400 {
            arguments.append("weight: \(SwiftUILiteral.number(weight))")
        }
        if italic {
            arguments.append("italic: true")
        }
        return arguments.joined(separator: ", ")
    }

    /// Every distinct style the text nodes under `roots` set, largest first, then heaviest,
    /// then by the arguments; a variable `theme` has no token for is left at its default.
    static func styles(in roots: [PenNode], theme: SwiftUITheme?) -> [Self] {
        var styles: Set<Self> = []
        var pending = roots
        while let node = pending.popLast() {
            if case let .text(data) = node.kind {
                styles.insert(Self(data, theme: theme))
            }
            pending.append(contentsOf: node.kind.inlineChildrenIfPresent ?? [])
        }
        return styles.sorted {
            ($1.points, $1.weight, $0.arguments) < ($0.points, $0.weight, $1.arguments)
        }
    }

    /// The style `data` sets.
    private init(_ data: PenNode.TextData, theme: SwiftUITheme?) {
        switch data.fontFamily {
        case let .literal(name)?:
            family = SwiftUILiteral.string(name)
        case let .variable(name)?:
            family = theme?.tokens[name].flatMap { $0.type == .string ? $0 : nil }.map(Self.reading)
        case nil:
            family = nil
        }
        switch data.fontSize {
        case let .literal(value)?:
            size = SwiftUILiteral.number(value)
            points = value
        case let .variable(name)?:
            let token = theme?.tokens[name].flatMap { $0.type == .number ? $0 : nil }
            points = token?.cases.first?.number ?? PenTextMeasurer.defaultFontSize
            size = token.map(Self.reading) ?? SwiftUILiteral.number(points)
        case nil:
            points = PenTextMeasurer.defaultFontSize
            size = SwiftUILiteral.number(points)
        }
        weight = data.fontWeight?.literalValue.map(PenFontWeight.cssWeight) ?? 400
        italic = data.fontStyle?.literalValue?.lowercased() == "italic"
    }

    /// The `PenCatalogReading` of `token` under the sheet's `theme`.
    private static func reading(_ token: SwiftUITheme.Token) -> String {
        ".init(\(token.member), in: theme)"
    }
}
