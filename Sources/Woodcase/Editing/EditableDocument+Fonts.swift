//
//  EditableDocument+Fonts.swift
//  Woodcase
//

import Foundation

extension EditableDocument {
    /// Registers the faces a settled read of this document measures in — the one place
    /// ``SettledTree`` asks.
    ///
    /// The document's declared fonts first, then the offline half of the Google Fonts
    /// chain, through the resolver on ``readContext``: system faces and the on-disk
    /// cache, never a download. With no resolver only the declared local files register,
    /// and everything else measures in whatever the process already has.
    ///
    /// ## Declared fonts
    ///
    /// A document that declares its own fonts — the root `fonts` array,
    /// ``PenDocument/fonts`` — registers them here, **ahead of** Google Fonts, with each
    /// url resolved against ``PenReadContext/sourceURL`` the way an import path is. So
    /// every settled read — `tree`, `lint`, a write's preview, a script — measures in
    /// the declared face, and the Google chain that follows skips a family the
    /// declaration placed. With a resolver, a remote declaration comes from the font
    /// cache and a failure is reported
    /// (``GoogleFontResolver/registerDeclaredFonts(of:relativeTo:diagnostics:)``); with
    /// none, local files still register
    /// (``GoogleFontResolver/registerLocalDeclaredFonts(of:relativeTo:)``), because
    /// they are the document's own data rather than this machine's cache.
    ///
    /// - Parameter resolved: The expanded, variable-resolved document about to be laid out.
    func registerFonts(forSettling resolved: PenDocument) {
        Self.registerFonts(forSettling: resolved, fonts: readContext.fonts, sourceURL: readContext.sourceURL)
    }

    /// ``registerFonts(forSettling:)`` for a caller holding the read context's parts
    /// rather than the document.
    ///
    /// - Parameters:
    ///   - resolved: The expanded document about to be laid out.
    ///   - fonts: The resolver, or `nil` to register only declared local files.
    ///   - sourceURL: The file relative font paths resolve against.
    static func registerFonts(forSettling resolved: PenDocument, fonts: GoogleFontResolver?, sourceURL: URL?) {
        guard let fonts else {
            GoogleFontResolver.registerLocalDeclaredFonts(of: resolved, relativeTo: sourceURL)
            return
        }
        fonts.registerDeclaredFonts(of: resolved, relativeTo: sourceURL)
        fonts.prepareCachedFonts(for: resolved)
    }
}
