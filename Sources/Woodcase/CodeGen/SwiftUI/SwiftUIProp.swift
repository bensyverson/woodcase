//
//  SwiftUIProp.swift
//  Woodcase
//

/// One prop of a generated component, as its view struct declares and reads it: a
/// `public let` of a SwiftUI type, an init parameter defaulted to what the component
/// draws, and the node whose paint or text reads it.
///
/// A prop is bound only where the body can read it: a text prop on a `text` node (its
/// `Text` reads the `String`), a color prop on a node whose first paint is a solid color
/// (that layer is the `Color`; so is the paint of a text or an icon, which a second prop on
/// the node reads with `@fill`), an image prop on a node whose first paint is a local image
/// (that layer draws the `Image`, resizable, placed by the fill's mode), or on a node whose
/// first paint is a color the instances replace with a picture (the `Image?` is drawn over
/// that color, when a caller passes one), an icon prop on an icon node (the glyph, as the
/// `PenIconShape` that draws it), and a prop of the component's root, whose paint is the
/// root's. Callers pass an `Image` rather than a URL, so a view is free to hand in any image,
/// not only a bundled one.
struct SwiftUIProp: Friendly {
    /// What the prop carries, and so its Swift type.
    enum Kind: String, Friendly {
        /// A text node's copy: `String`.
        case text
        /// A solid color: `Color`.
        case color
        /// An image fill: `Image`.
        case image
        /// An icon's glyph: `PenIconShape`.
        case icon

        /// The Swift type the struct declares the prop as.
        var swiftType: String {
            switch self {
            case .text: "String"
            case .color: "Color"
            case .image: "Image"
            case .icon: "PenIconShape"
            }
        }
    }

    /// The prop's Swift identifier.
    var name: String

    /// What it carries.
    var kind: Kind

    /// The analyzed prop it comes from.
    var definition: PropDefinition

    /// Whether an image prop is drawn over the node's own color rather than in place of an
    /// image fill: it is `nil` until a caller passes one, and the color shows beneath.
    var overlaysColor = false

    /// Whether a color prop's node draws no paint of its own, so the prop is an optional
    /// color the body draws as a layer, clear until a caller passes one.
    var paintsNothing = false

    /// The icon library and weight an icon prop's glyph is drawn in: the node's own, since
    /// an instance names only the glyph.
    var iconFont: IconFont?

    /// The font an icon node draws its glyph in.
    struct IconFont: Friendly {
        /// The library's name: `lucide`.
        var library: String
        /// The weight of a variable library, when the node sets one.
        var weight: Double?
    }

    /// The parameter's default: what the component draws when no instance overrides it.
    var defaultValue: String

    /// The theme's color a color prop defaults to, when its default is a variable: the
    /// prop is then optional, and the body reads ``themedRead``.
    var themedDefault: SwiftUITheme.Token?

    /// Whether the prop is an optional the caller leaves `nil`, because the variants of the
    /// set it belongs to default it differently: each variant reads it falling back to its
    /// own default (``variantFallback``).
    var nilByDefault = false

    /// What a variant of a set draws where the caller passes nothing: the variant's own
    /// default of a prop that is ``nilByDefault``, spelled as the init would default it.
    var variantFallback: String?

    /// The prop `definition` becomes on `target`, the node its path names, or `nil` when
    /// the body cannot read it there. A color default that names a variable of `theme` is
    /// `nil`, read through the theme; one the emitter cannot write (a malformed color, a
    /// variable the theme lacks) is named in `unemitted` and falls back to clear.
    init?(_ definition: PropDefinition, target: PenNode?, theme: SwiftUITheme? = nil, unemitted: inout [String]) {
        guard let target, let kind = Self.kind(of: definition.type, on: target) else { return nil }
        name = SwiftUIProp.identifier(definition.name)
        self.kind = kind
        self.definition = definition
        paintsNothing = kind == .color && Self.boundFill(of: target) == nil
        if kind == .image, case .image? = Self.boundFill(of: target) {} else {
            overlaysColor = kind == .image
        }
        if case let .icon(data) = target.kind, let library = data.library?.literalValue {
            iconFont = IconFont(library: library, weight: data.weight?.literalValue)
        }
        let spelling: String? = if case let .string(value)? = definition.defaultValue {
            value
        } else {
            nil
        }
        switch kind {
        case .text:
            defaultValue = SwiftUILiteral.string(spelling ?? "")
        case .color where paintsNothing:
            defaultValue = "nil"
        case .color:
            let color: PenValue<String>? = spelling.map { $0.hasPrefix("$") ? .variable(String($0.dropFirst())) : .literal($0) }
            if case let .variable(variable)? = color, let token = theme?.tokens[variable], token.type == .color {
                themedDefault = token
                defaultValue = "nil"
                return
            }
            defaultValue = Self.color(color) ?? {
                unemitted.append("the \(definition.name) default \(spelling ?? "color") (drawn clear)")
                return "Color.clear"
            }()
        case .image:
            defaultValue = overlaysColor ? "nil" : spelling.flatMap(Self.image) ?? "Image(systemName: \"photo\")"
        case .icon:
            defaultValue = Self.iconArgument(spelling ?? "", in: iconFont) ?? "PenIconShape(file: \"\", glyph: 0)"
        }
    }

    /// Whether the prop can be left `nil` and drawn as each variant of a set defaults it: a
    /// text, or a color that paints a solid color and reads no theme variable.
    var canDefaultPerVariant: Bool {
        switch kind {
        case .text: true
        case .color: themedDefault == nil && !paintsNothing
        case .image, .icon: false
        }
    }

    /// The type the struct declares the prop as: the kind's, optional when the default is
    /// the theme's.
    var swiftType: String {
        themedDefault == nil && !overlaysColor && !paintsNothing && !nilByDefault ? kind.swiftType : kind.swiftType + "?"
    }

    /// What the body reads: the prop, or — when it defaults to the theme's color — the prop
    /// falling back to the theme: `tint ?? theme.accent`; in a variant of a set whose
    /// variants default it differently, the prop falling back to the variant's own.
    var themedRead: String {
        if let variantFallback {
            return "\(name) ?? \(variantFallback)"
        }
        return paintsNothing ? "\(name) ?? Color.clear" : themedDefault.map { "\(name) ?? \($0.read)" } ?? name
    }

    /// The init's parameter: `label: String = "Total"`.
    ///
    /// An image prop's is `image: Image? = nil`, its default applied in the init's body
    /// (``assignment``): the default loads from `Bundle.module`, which SwiftPM declares
    /// internal, and a public init's default argument may not name an internal symbol.
    var parameter: String {
        switch kind {
        case .text, .color, .icon: "\(name): \(swiftType) = \(defaultValue)"
        case .image: "\(name): \(kind.swiftType)? = nil"
        }
    }

    /// The init's line that stores the parameter: `self.label = label`.
    var assignment: String {
        switch kind {
        case .text, .color, .icon: "        self.\(name) = \(name)"
        case .image: overlaysColor ? "        self.\(name) = \(name)" : "        self.\(name) = \(name) ?? \(defaultValue)"
        }
    }

    /// `value`, set by an instance's override, as this prop's argument; `nil` when it
    /// cannot be written (a color variable, a remote image).
    func argument(_ value: PropMapper.Value) -> String? {
        switch (kind, value) {
        case let (.text, .string(text)): SwiftUILiteral.string(text)
        case let (.color, .color(color)): Self.color(color)
        case let (.image, .imageURL(url)): Self.image(url)
        case let (.icon, .icon(glyph)):
            Self.iconArgument(glyph, in: iconFont)
        default: nil
        }
    }

    // MARK: - Spellings

    /// The `PenIconShape` of glyph `name` in the node's font, or `nil` for no font.
    private static func iconArgument(_ name: String, in font: IconFont?) -> String? {
        font.flatMap { SwiftUINodeEmitter.iconShape(library: $0.library, name: name, weight: $0.weight) }
    }

    /// A color the support file's `Color(hex:)` writes, or `nil` for a variable or a
    /// malformed literal.
    private static func color(_ value: PenValue<String>?) -> String? {
        guard case let .literal(hex)? = value, let parsed = PenHexColor(hex) else { return nil }
        return SwiftUILiteral.color(parsed)
    }

    /// The bundled image at `url`, or `nil` when it is not beside the .pen file.
    private static func image(_ url: String) -> String? {
        SwiftUINodeEmitter.resourceName(url).map { "Image(penResource: \(SwiftUILiteral.string($0)), bundle: .module)" }
    }

    /// The kind a prop of `type` has on `node`, or `nil` when the body cannot read it.
    private static func kind(of type: PropType, on node: PenNode) -> Kind? {
        switch (type, node.kind) {
        case (.string, .text): return .text
        case let (.icon, .icon(data)):
            guard let library = data.library?.literalValue,
                  SwiftUINodeEmitter.iconShape(library: library, name: data.icon?.literalValue ?? "", weight: nil) != nil
            else { return nil }
            return .icon
        case (.color, _), (.imageURL, _):
            guard let fill = boundFill(of: node) else {
                return type == .color && paintsNone(node) ? .color : nil
            }
            switch fill {
            case .shorthand, .color: return type == .color ? .color : .image
            case let .image(image): return type == .imageURL && image.url.flatMap(SwiftUINodeEmitter.resourceName) != nil ? .image : nil
            default: return nil
            }
        default: return nil
        }
    }

    /// The index in `fills.all` of the paint a color or image prop reads — the first
    /// solid color or image with a URL, as ``ComponentAnalyzer`` infers it.
    static func boundFillIndex(_ fills: PenFills?) -> Int? {
        fills?.all.firstIndex { fill in
            switch fill {
            case .shorthand, .color: true
            case let .image(image): image.url != nil
            default: false
            }
        }
    }

    /// Whether `node` is a kind with fills that holds none.
    private static func paintsNone(_ node: PenNode) -> Bool {
        switch node.kind {
        case .frame, .rectangle, .ellipse, .text, .icon: ComponentAnalyzer.fills(of: node)?.all.isEmpty ?? true
        default: false
        }
    }

    /// The paint a color or image prop on `node` reads.
    private static func boundFill(of node: PenNode) -> PenFill? {
        let fills: PenFills? = switch node.kind {
        case let .frame(data): data.fills
        case let .rectangle(data): data.fills
        case let .ellipse(data): data.fills
        case let .text(data): data.fills
        case let .icon(data): data.fills
        default: nil
        }
        return boundFillIndex(fills).flatMap { fills?.all[$0] }
    }

    /// `name` as a lower-camel-case Swift identifier, back-quoted when it is a keyword.
    static func identifier(_ name: String) -> String {
        let words = name.split { !($0.isLetter || $0.isNumber) || !$0.isASCII }
        var joined = words.enumerated().map { index, word in
            index == 0 ? word.prefix(1).lowercased() + word.dropFirst() : word.prefix(1).uppercased() + word.dropFirst()
        }.joined()
        if joined.isEmpty || joined.first?.isNumber == true {
            joined = "prop" + joined
        }
        if joined == "body" {
            // The view's own `body`.
            joined = "bodyValue"
        }
        return keywords.contains(joined) ? "`\(joined)`" : joined
    }

    /// Swift keywords a prop could be named, which need back quotes as identifiers.
    private static let keywords: Set<String> = [
        "as", "break", "case", "catch", "class", "continue", "default", "defer", "do", "else", "enum", "extension",
        "false", "for", "func", "guard", "if", "import", "in", "init", "inout", "internal", "is", "let", "nil",
        "operator", "private", "protocol", "public", "repeat", "return", "self", "static", "struct", "subscript",
        "super", "switch", "throw", "throws", "true", "try", "typealias", "var", "where", "while",
    ]
}
