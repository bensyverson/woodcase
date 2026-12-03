//
//  PenBoardRenderer.swift
//  Woodcase
//

import Foundation

/// Draws a document's boards offscreen: the one pipeline `woodcase render`, an app's
/// export and print, and a Quick Look extension share.
///
/// ``prepare(_:boards:options:diagnostics:isolation:)`` settles the document — resolves
/// its variables under a theme, prepares fonts and images (online or offline), lays it
/// out — and returns a ``PenBoardScene``, which draws the chosen boards to PNG, one
/// multi-page PDF, or SVG:
///
/// ```swift
/// let source = try await PenBoardSource.read(at: url)
/// let options = PenBoardRenderOptions(network: .offline, fonts: fonts, images: images)
/// let scene = await PenBoardRenderer.prepare(source, boards: .first, options: options)
/// let thumbnail = try scene.png(scale: 1).first?.data
/// ```
///
/// The boards are every page's, page by page.
///
/// Only the chosen boards are settled: a document cut to them (and its pages' top-level
/// connections) is resolved and laid out, since one top-level frame's layout never
/// depends on another's. ``PenBoardSelection/all`` settles the whole document, exactly as
/// `woodcase render` always has.
public enum PenBoardRenderer {
    /// Settles `source` and returns the scene that draws the chosen boards.
    ///
    /// - Parameters:
    ///   - source: The document and where it lives.
    ///   - selection: Which boards to draw. Defaults to all.
    ///   - options: The theme, variable values, network access and resolvers.
    ///   - diagnostics: Where to report fonts and images that could not be had, or `nil`.
    ///   - isolation: The caller's actor, filled in by `#isolation`; the scene is made there.
    /// - Returns: The scene; its ``PenBoardScene/boards`` is empty when nothing is eligible.
    public static func prepare(
        _ source: PenBoardSource,
        boards selection: PenBoardSelection = .all,
        options: PenBoardRenderOptions,
        diagnostics: PenDiagnosticCollector? = nil,
        isolation _: isolated (any Actor)? = #isolation
    ) async -> PenBoardScene {
        let boardsByPage = source.document.pages.map { page in
            page.children.filter { node in
                guard case .frame = node.kind else { return false }
                guard let theme = options.theme else { return true }
                return ThemeCombination.frameMatches(theme: node.common.theme, combination: theme)
            }
        }
        let eligible = boardsByPage.flatMap(\.self)

        let chosen: [PenNode]
        let settled: Settled
        switch selection {
        case .all:
            chosen = eligible
            settled = await settle(source.document, from: source, options: options, diagnostics: diagnostics)
        case let .ids(ids):
            let byID = Dictionary(eligible.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            var seen: Set<String> = []
            chosen = ids.compactMap { id in seen.insert(id).inserted ? byID[id] : nil }
            settled = await settle(cut(source.document, to: chosen), from: source, options: options, diagnostics: diagnostics)
        case .first:
            // Reading order is an order on one canvas: the first page with a board.
            let canvas = boardsByPage.first { !$0.isEmpty } ?? []
            guard let topmost = PenBoardSelection.topmost(of: canvas) else {
                chosen = []
                settled = Settled(document: cut(source.document, to: []), rects: [:])
                break
            }
            let top = await settle(cut(source.document, to: [topmost]), from: source, options: options, diagnostics: diagnostics)
            let first = PenBoardSelection.firstInReadingOrder(of: canvas) { board in
                top.rects[board.id]?.height ?? 0
            } ?? topmost
            chosen = [first]
            settled = first.id == topmost.id
                ? top
                : await settle(cut(source.document, to: [first]), from: source, options: options, diagnostics: diagnostics)
        }

        return PenBoardScene(
            processedDocument: settled.document,
            layoutRects: settled.rects,
            imageProvider: imageProvider(for: source, options: options),
            postIt: options.postIt,
            boards: chosen.compactMap { board in
                settled.rects[board.id].map { PenBoardScene.Board(id: board.id, name: board.common.name, rect: $0) }
            }
        )
    }

    /// A settled document: resolved, and laid out.
    private struct Settled {
        /// The variable-resolved document.
        let document: PenDocument
        /// Its layout.
        let rects: [String: PenRect]
    }

    /// The document with each page cut to its boards among `boards` and its top-level
    /// connections, in document order.
    private static func cut(_ document: PenDocument, to boards: [PenNode]) -> PenDocument {
        let kept = Set(boards.map(\.id))
        return document.mappingPageChildren { children in
            children.filter { node in
                if case .connection = node.kind {
                    return true
                }
                return kept.contains(node.id)
            }
        }
    }

    /// Resolves the document's variables, prepares its fonts and images, and lays it out.
    private static func settle(
        _ document: PenDocument,
        from source: PenBoardSource,
        options: PenBoardRenderOptions,
        diagnostics: PenDiagnosticCollector?
    ) async -> Settled {
        let resolved = PenVariableResolver.resolve(
            document, theme: options.theme ?? [:], overrides: options.variableOverrides
        )
        switch options.network {
        case .online:
            await options.fonts.prepareFonts(for: resolved, relativeTo: source.documentURL, diagnostics: diagnostics)
            await options.images.prepareImages(for: resolved, diagnostics: diagnostics)
        case .offline:
            options.fonts.registerDeclaredFonts(of: resolved, relativeTo: source.documentURL, diagnostics: diagnostics)
            options.fonts.prepareCachedFonts(for: resolved, diagnostics: diagnostics)
        }
        return Settled(document: resolved, rects: PenLayoutEngine.layout(resolved))
    }

    /// Serves image fills from beside the document and from the remote-image cache — a
    /// disk read either way, so it is the same online and offline; offline, a remote image
    /// nobody downloaded is simply absent and draws the loading gray.
    private static func imageProvider(for source: PenBoardSource, options: PenBoardRenderOptions) -> PenRenderer.ImageProvider {
        let images = options.images
        guard let directory = source.resourceDirectory else {
            return { url in RemoteImageResolver.isRemote(url) ? images.cachedImage(for: url) : nil }
        }
        return PenRenderer.imageProvider(relativeTo: directory, remote: images)
    }
}
