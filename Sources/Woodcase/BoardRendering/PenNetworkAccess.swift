//
//  PenNetworkAccess.swift
//  Woodcase
//

/// Whether a render may reach the network for what a document names and this machine
/// lacks: a Google Fonts face, a remote declared font, a remote image fill.
///
/// A named fact rather than a flag, because the same fact decides two things — where
/// fonts come from and where images come from — and a sandboxed caller needs both
/// decided the same way.
public enum PenNetworkAccess: String, Friendly, CaseIterable {
    /// Download what is missing before drawing, as `woodcase render` and `shot` do:
    /// ``GoogleFontResolver/prepareFonts(for:relativeTo:diagnostics:)`` and
    /// ``RemoteImageResolver/prepareImages(for:diagnostics:)``.
    case online

    /// Never reach the network. Fonts come from the system, the document's own local
    /// declared files and the font cache (``GoogleFontResolver/registerDeclaredFonts(of:relativeTo:diagnostics:)``
    /// and ``GoogleFontResolver/prepareCachedFonts(for:diagnostics:)``); a family none of
    /// them has is drawn in ``PenTextMeasurer/defaultFontFamily``. Images come from disk
    /// and from what the remote-image cache already holds; any other fill draws
    /// ``PenImageLoadingPlaceholder``'s gray. For a sandboxed caller with no network, such
    /// as a Quick Look extension.
    case offline
}
