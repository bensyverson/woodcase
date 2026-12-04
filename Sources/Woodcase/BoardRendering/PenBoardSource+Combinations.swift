//
//  PenBoardSource+Combinations.swift
//  Woodcase
//

import Foundation

public extension PenBoardSource {
    /// The theme combinations of a document, each expanded for the canvas on demand.
    ///
    /// Expanding every combination up front holds one document per combination at once
    /// (4 axes of 3 options is 81); this holds the document once and expands one
    /// combination per ``source(under:)`` call, so a caller that draws and drops each
    /// keeps one alive at a time. It owns no ``EditableDocument``, so it outlives the
    /// read that made it.
    struct Combinations: Sendable {
        /// Every combination, in ``ThemeCombination`` order.
        public let themes: [[String: String]]

        private let document: PenDocument
        private let imported: [String: PenNode]
        private let documentURL: URL?
        private let sourceURL: URL?
        private let fonts: GoogleFontResolver?

        /// Captures what an expansion reads from an open document.
        ///
        /// - Parameters:
        ///   - document: The open document; its imports resolve through its own
        ///     ``EditableDocument/readContext``.
        ///   - documentURL: The `.pen` file or `.umbra` bundle it lives in, or `nil`.
        ///   - pins: Axes fixed to one option (``ThemeCombination/allCombinations(from:pins:)``).
        public init(of document: EditableDocument, documentURL: URL? = nil, pins: [String: String] = [:]) {
            let materialized = document.materializeWithImports()
            self.document = materialized
            themes = ThemeCombination.allCombinations(from: materialized.themes, pins: pins)
            imported = document.importedStore.expansionRegistry
            self.documentURL = documentURL
            sourceURL = document.readContext.sourceURL
            fonts = document.readContext.fonts
        }

        /// Expands the document under one theme.
        ///
        /// - Parameter theme: The theme axes the board will be drawn under; see
        ///   ``PenBoardSource/init(_:documentURL:theme:)``.
        /// - Returns: The source. Nothing here keeps it, so it is freed with the caller's.
        public func source(under theme: [String: String]) -> PenBoardSource {
            let expanded = PenRefExpander.expand(
                document, for: .canvas, imported: imported, theme: theme
            ) { [sourceURL, fonts] in
                EditableDocument.registerFonts(forSettling: $0, fonts: fonts, sourceURL: sourceURL)
            }
            return PenBoardSource(expanded: expanded, documentURL: documentURL)
        }

        /// Expands the document under one theme, then expands it again if preparing its
        /// fonts changed which faces are registered.
        ///
        /// An instance of a variants set that writes no `x` or `y` is placed from text
        /// measured in the set's faces, so an expansion made before a font was downloaded
        /// places it from a fallback face. The download happens after expansion (it reads
        /// the expanded document to learn which fonts it names), so the expansion is
        /// repeated once it lands. The second pass costs nothing when no font arrived.
        ///
        /// - Parameters:
        ///   - theme: The theme axes the board will be drawn under; see
        ///     ``PenBoardSource/init(_:documentURL:theme:)``.
        ///   - prepare: Prepares the fonts of the expanded document, downloading any that
        ///     are missing; it is handed the document expanded for the canvas, which it
        ///     should resolve under the same theme and overrides the render will use.
        ///   - isolation: The caller's actor, filled in by `#isolation`.
        /// - Returns: The source, expanded with the faces `prepare` registered in place.
        public func source(
            under theme: [String: String], preparing prepare: (PenDocument) async -> Void,
            isolation _: isolated (any Actor)? = #isolation
        ) async -> PenBoardSource {
            let generation = PenFontRegistry.generation
            let first = source(under: theme)
            await prepare(first.document)
            return PenFontRegistry.generation == generation ? first : source(under: theme)
        }
    }
}
