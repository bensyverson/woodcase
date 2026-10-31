//
//  PenBoardRenderOptions.swift
//  Woodcase
//

/// How ``PenBoardRenderer`` settles a document before drawing it: under which theme,
/// with which variable values, and whether it may reach the network for fonts and images.
///
/// Not ``Friendly``: it holds the resolvers and the post-it drawing functions.
public struct PenBoardRenderOptions: Sendable {
    /// The theme combination to draw under, one option per axis (``ThemeCombination``),
    /// or `nil` to draw the document as the canvas shows it.
    ///
    /// A combination is merged over the first option of every axis, and only the boards
    /// ``ThemeCombination/frameMatches(theme:combination:)`` allows under it are eligible —
    /// `woodcase render`'s rule, which draws each combination into its own folder. `nil`
    /// resolves with each axis's first option and leaves every board eligible, each drawn
    /// under its own `theme` pins, as the editor shows it.
    public var theme: [String: String]?

    /// Variable values that win over the document's own (`woodcase render --vars`).
    public var variableOverrides: [String: AnyCodable]

    /// Whether fonts and images may be downloaded; see ``PenNetworkAccess``.
    public var network: PenNetworkAccess

    /// The font resolver: whose cache is read and, online, filled.
    public var fonts: GoogleFontResolver

    /// The remote-image resolver: whose cache is read and, online, filled.
    public var images: RemoteImageResolver

    /// The words and identity colors notes, prompts and contexts are drawn with.
    public var postIt: PenPostIt.DrawingOptions

    /// Options for a render.
    ///
    /// - Parameters:
    ///   - theme: The combination to draw under, or `nil` for the canvas's view.
    ///   - variableOverrides: Variable values that win over the document's.
    ///   - network: Whether fonts and images may be downloaded. Defaults to online.
    ///   - fonts: The font resolver — ``GoogleFontResolver/shared`` for `$WOODCASE_HOME/fonts`,
    ///     or one over a cache in a sandboxed caller's own container. Named by every caller,
    ///     never defaulted: a library default to the shared resolver would let a test
    ///     measure in whatever faces the machine's cache holds (`HermeticNetworkTests`).
    ///   - images: The remote-image resolver — ``RemoteImageResolver/shared``, or one of the
    ///     caller's own.
    ///   - postIt: The post-it drawing options. Defaults to English and each identity's
    ///     ``ActorColor``.
    public init(
        theme: [String: String]? = nil,
        variableOverrides: [String: AnyCodable] = [:],
        network: PenNetworkAccess = .online,
        fonts: GoogleFontResolver,
        images: RemoteImageResolver,
        postIt: PenPostIt.DrawingOptions = PenPostIt.DrawingOptions()
    ) {
        self.theme = theme
        self.variableOverrides = variableOverrides
        self.network = network
        self.fonts = fonts
        self.images = images
        self.postIt = postIt
    }
}
