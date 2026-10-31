//
//  PenBoardSource.swift
//  Woodcase
//

import Foundation

/// A document whose boards ``PenBoardRenderer`` draws: its tree with every `ref`
/// expanded for the canvas, and where it lives, which relative image fills and declared
/// fonts resolve against.
///
/// Read one from a path with ``read(at:diagnostics:fonts:isolation:)``, or take an open
/// document's current state, unsaved edits and all, with ``init(_:documentURL:)``.
public struct PenBoardSource: Friendly {
    /// The document, expanded for the canvas (``EditableDocument/expanded(for:)`` with
    /// ``PenRefExpander/Purpose/canvas``) and not yet variable-resolved.
    public var document: PenDocument

    /// The `.pen` file the document is read from — `document.pen` for a bundle — or `nil`
    /// for a document with no file, whose relative fills and fonts then resolve nowhere.
    public var documentURL: URL?

    /// The folder relative image fills and declared fonts resolve against: the one
    /// holding ``documentURL`` (``PenLocation/resourceDirectory``).
    public var resourceDirectory: URL? {
        documentURL?.deletingLastPathComponent()
    }

    /// A source from a document already expanded for the canvas.
    ///
    /// - Parameters:
    ///   - document: The expanded document.
    ///   - documentURL: The `.pen` file or `.umbra` bundle it lives in, or `nil`.
    public init(expanded document: PenDocument, documentURL: URL? = nil) {
        self.document = document
        self.documentURL = documentURL.map { PenLocation($0).document }
    }

    /// A source from an open document's current state, so a render shows its unsaved
    /// edits.
    ///
    /// - Parameters:
    ///   - document: The open document; its imports resolve through its own
    ///     ``EditableDocument/readContext``.
    ///   - documentURL: The `.pen` file or `.umbra` bundle it lives in, or `nil`.
    public init(_ document: EditableDocument, documentURL: URL? = nil) {
        self.init(expanded: document.expanded(for: .canvas), documentURL: documentURL)
    }

    /// Reads a source from a `.pen` file or a `.umbra` bundle, under the file's shared
    /// lock, with the libraries its `imports` name read from beside it.
    ///
    /// - Parameters:
    ///   - url: The `.pen` file, the bundle, or the `document.pen` inside one.
    ///   - diagnostics: A collector for the parse's warnings and the libraries it could
    ///     not read, or `nil`.
    ///   - fonts: The font resolver the read settles through, or `nil` for the faces the
    ///     process already has.
    ///   - isolation: The caller's actor, filled in by `#isolation`.
    /// - Returns: The source.
    /// - Throws: ``PenFileError`` when the file cannot be opened or locked, and
    ///   ``PenParserError`` when it is not a readable `.pen` document.
    public static func read(
        at url: URL,
        diagnostics: PenDiagnosticCollector? = nil,
        fonts: GoogleFontResolver? = nil,
        isolation: isolated (any Actor)? = #isolation
    ) async throws -> PenBoardSource {
        try await PenFileTransaction.read(at: url, diagnostics: diagnostics, fonts: fonts, isolation: isolation) { editable in
            if let diagnostics {
                editable.readContext.libraries.report(into: diagnostics)
            }
            return PenBoardSource(editable, documentURL: url)
        }.value
    }
}
