//
//  PenBoardScene.swift
//  Woodcase
//

import CoreGraphics
import Foundation

/// A settled document and the boards to draw from it: PNG, one multi-page PDF, or SVG.
///
/// ``PenBoardRenderer/prepare(_:boards:options:diagnostics:isolation:)`` makes one. Its
/// first four properties are exactly what an editor's canvas already holds after a
/// pipeline run — the expanded, resolved document, its layout, the image provider and the
/// post-it options, the same four Penumbra's clipboard draws a selection from — so an app
/// can also build a scene from its own run, and its export of a board then matches
/// both the CLI's render and its copy of a selection.
///
/// A board is drawn framed on its layout rect, as `woodcase render` and Pen's export
/// frame one: the PNG and the PDF page are the board's size, and the PNG adds every
/// top-level connection whose two ends fall inside it.
///
/// Not ``Friendly``: it holds the caller's image provider.
public struct PenBoardScene {
    /// A board the scene draws.
    public struct Board: Friendly {
        /// The board's id in ``PenBoardScene/processedDocument``.
        public let id: String
        /// The board's name, or `nil` when it has none.
        public let name: String?
        /// Its layout rect on the canvas, which frames its picture.
        public let rect: PenRect

        /// A board.
        ///
        /// - Parameters:
        ///   - id: Its id.
        ///   - name: Its name, or `nil`.
        ///   - rect: Its layout rect on the canvas.
        public init(id: String, name: String?, rect: PenRect) {
            self.id = id
            self.name = name
            self.rect = rect
        }
    }

    /// One board's encoded picture.
    public struct Picture: Friendly {
        /// The board drawn.
        public let board: Board
        /// The PNG or SVG bytes.
        public let data: Data
    }

    /// A board that could not be drawn.
    public enum RenderError: Error, Equatable, CustomStringConvertible {
        /// CoreGraphics would not make the board's bitmap, or ImageIO would not encode it.
        case boardFailed(Board)

        /// The failure, naming the board.
        public var description: String {
            switch self {
            case let .boardFailed(board):
                "Failed to render frame '\(board.name ?? board.id)'"
            }
        }
    }

    /// The expanded, variable-resolved document the layout ran on.
    public var processedDocument: PenDocument

    /// The settled rects, parent-relative.
    public var layoutRects: [String: PenRect]

    /// Loads the images image fills name.
    public var imageProvider: PenRenderer.ImageProvider

    /// The words and identity colors notes are drawn with.
    public var postIt: PenPostIt.DrawingOptions

    /// The boards to draw, in order.
    public var boards: [Board]

    /// A scene from a settled document.
    ///
    /// - Parameters:
    ///   - processedDocument: The expanded, resolved document.
    ///   - layoutRects: Its layout.
    ///   - imageProvider: Loads image fills. Defaults to none, which draws the loading gray.
    ///   - postIt: The post-it drawing options.
    ///   - boards: The boards to draw, in order.
    public init(
        processedDocument: PenDocument,
        layoutRects: [String: PenRect],
        imageProvider: @escaping PenRenderer.ImageProvider = { _ in nil },
        postIt: PenPostIt.DrawingOptions = PenPostIt.DrawingOptions(),
        boards: [Board]
    ) {
        self.processedDocument = processedDocument
        self.layoutRects = layoutRects
        self.imageProvider = imageProvider
        self.postIt = postIt
        self.boards = boards
    }

    /// One board as a bitmap.
    ///
    /// - Parameters:
    ///   - board: The board.
    ///   - scale: Pixels per point.
    /// - Returns: The image, the board's size × `scale`, or `nil` when the bitmap
    ///   cannot be made.
    public func image(of board: Board, scale: CGFloat) -> CGImage? {
        PenRenderer.render(
            processedDocument, layoutRects: layoutRects,
            size: CGSize(width: board.rect.width, height: board.rect.height),
            scale: scale, rootNodeID: board.id, imageProvider: imageProvider, postIt: postIt
        )
    }

    /// Every board as PNG.
    ///
    /// - Parameter scale: Pixels per point.
    /// - Returns: One picture per board, in order.
    /// - Throws: ``RenderError/boardFailed(_:)`` for the first board that cannot be drawn.
    public func png(scale: CGFloat) throws -> [Picture] {
        try boards.map { board in
            guard let image = image(of: board, scale: scale), let data = try? PNGEncoder.encode(image) else {
                throw RenderError.boardFailed(board)
            }
            return Picture(board: board, data: data)
        }
    }

    /// Every board as a page, at its own size, for ``PDFExporter``.
    ///
    /// - Parameter boxes: Each board's trim, bleed and art boxes, from the board's top
    ///   left. Defaults to none.
    /// - Returns: The pages, in order.
    public func pdfPages(
        boxes: (Board) -> PDFExporter.PageBoxes = { _ in PDFExporter.PageBoxes() }
    ) -> [PDFExporter.Page] {
        boards.compactMap { board in
            PDFExporter.Page(
                frame: board.id, of: processedDocument, layoutRects: layoutRects,
                imageProvider: imageProvider, postIt: postIt, boxes: boxes(board)
            )
        }
    }

    /// Every board as one page of one PDF.
    ///
    /// - Parameters:
    ///   - options: The document's title, output intent and PDF/X marker. Defaults to
    ///     none of them.
    ///   - boxes: Each board's trim, bleed and art boxes, from the board's top left.
    ///     Defaults to none.
    /// - Returns: The PDF's bytes.
    /// - Throws: ``PDFExporter/ExportError`` when CoreGraphics refuses a context or the
    ///   output intent's profile cannot be read.
    public func pdf(
        options: PDFExporter.DocumentOptions = PDFExporter.DocumentOptions(),
        boxes: (Board) -> PDFExporter.PageBoxes = { _ in PDFExporter.PageBoxes() }
    ) throws -> Data {
        try PDFExporter.data(pages: pdfPages(boxes: boxes), options: options)
    }

    /// Every board as an SVG document, framed on its layout rect.
    ///
    /// - Returns: One picture per board, in order.
    public func svg() -> [Picture] {
        boards.compactMap { board in
            SVGExporter.data(
                processedDocument, layoutRects: layoutRects, rootNodeID: board.id, region: board.rect,
                imageProvider: imageProvider, postIt: postIt
            ).map { Picture(board: board, data: $0) }
        }
    }
}
