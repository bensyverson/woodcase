//
//  PenBoardRendererTests.swift
//  WoodcaseTests
//

import CoreGraphics
import Foundation
import ImageIO
import Testing
@testable import Woodcase

/// ``PenBoardRenderer`` draws the first board, a chosen set and every board, to PNG, one
/// multi-page PDF and SVG (leaf NNocVP, criterion Jyp).
///
/// The document has three boards: `top` (red, 100×80 at (400, 0)), `left` (blue, 120×60
/// at (0, 10)) and `below` (green, 50×50 at (0, 300)). `left` starts lower than `top` but
/// inside its vertical extent, so it shares the first row and, being leftmost, is first.
@Suite("Board renderer")
struct PenBoardRendererTests {
    static let document = """
    {"version": "2.20", "themes": {"mode": ["light", "dark"]}, "children": [
      {"type": "frame", "id": "top", "name": "Top", "x": 400, "y": 0, "width": 100, "height": 80, "layout": "none", "fill": "#FF0000"},
      {"type": "frame", "id": "left", "name": "Left", "x": 0, "y": 10, "width": 120, "height": 60, "layout": "none", "fill": "#0000FF"},
      {"type": "frame", "id": "below", "x": 0, "y": 300, "width": 50, "height": 50, "layout": "none", "fill": "#00FF00"},
      {"type": "frame", "id": "night", "x": 0, "y": 600, "width": 40, "height": 40, "layout": "none", "fill": "#000000", "theme": {"mode": "dark"}}
    ]}
    """

    /// The options every test renders with: offline, through resolvers that never fetch.
    private static func options(theme: [String: String]? = ["mode": "light"]) throws -> PenBoardRenderOptions {
        let fetcher = PenBoardRendererOfflineTests.RefusingFetcher()
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("PenBoardRendererTests-\(UUID().uuidString)")
        return PenBoardRenderOptions(
            theme: theme, network: .offline,
            fonts: GoogleFontResolver(cache: GoogleFontCache(rootDirectory: root.appendingPathComponent("fonts")), fetcher: fetcher),
            images: RemoteImageResolver(cache: RemoteImageCache(rootDirectory: root.appendingPathComponent("images")), fetcher: fetcher)
        )
    }

    private static func scene(_ selection: PenBoardSelection, theme: [String: String]? = ["mode": "light"]) async throws -> PenBoardScene {
        let source = try PenBoardSource(expanded: PenParser.parse(Data(document.utf8)))
        return try await PenBoardRenderer.prepare(source, boards: selection, options: options(theme: theme))
    }

    /// The RGBA of the pixel at the center of a PNG.
    private static func centerPixel(_ png: Data) throws -> [UInt8] {
        let image = try #require(CGImageSourceCreateWithData(png as CFData, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) })
        var pixel = [UInt8](repeating: 0, count: 4)
        let context = try #require(CGContext(
            data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.draw(image, in: CGRect(x: -image.width / 2, y: -image.height / 2, width: image.width, height: image.height))
        return pixel
    }

    private static func pixelSize(_ png: Data) throws -> CGSize {
        let image = try #require(CGImageSourceCreateWithData(png as CFData, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) })
        return CGSize(width: image.width, height: image.height)
    }

    private static func pageSizes(_ pdf: Data) throws -> [CGSize] {
        let document = try #require(CGDataProvider(data: pdf as CFData).flatMap(CGPDFDocument.init))
        return (0 ..< document.numberOfPages).compactMap { document.page(at: $0 + 1)?.getBoxRect(.mediaBox).size }
    }

    // MARK: - Selection

    @Test("The first board is the leftmost of the top row, not the topmost or the first in the file")
    func firstBoardIsReadingOrderFirst() async throws {
        #expect(try await Self.scene(.first).boards.map(\.id) == ["left"])
    }

    @Test("A chosen set draws in the order given, once each, skipping unknown ids")
    func chosenSetInGivenOrder() async throws {
        #expect(try await Self.scene(.ids(["below", "top", "below", "gone"])).boards.map(\.id) == ["below", "top"])
    }

    @Test("All boards draw in document order, without the one pinned to another theme")
    func allBoardsUnderACombination() async throws {
        #expect(try await Self.scene(.all).boards.map(\.id) == ["top", "left", "below"])
    }

    @Test("With no combination every board is eligible, the pinned one too")
    func allBoardsAsTheCanvasShowsThem() async throws {
        #expect(try await Self.scene(.all, theme: nil).boards.map(\.id) == ["top", "left", "below", "night"])
    }

    @Test("Boards carry their names and canvas rects")
    func boardsCarryNamesAndRects() async throws {
        let board = try #require(try await Self.scene(.first).boards.first)
        #expect(board.name == "Left")
        #expect(board.rect == PenRect(x: 0, y: 10, width: 120, height: 60))
    }

    // MARK: - PNG

    @Test("PNG: one picture per board at the board's size times the scale, showing that board")
    func png() async throws {
        let first = try await Self.scene(.first).png(scale: 2)
        #expect(first.map(\.board.id) == ["left"])
        #expect(try Self.pixelSize(first[0].data) == CGSize(width: 240, height: 120))
        #expect(try Self.centerPixel(first[0].data) == [0, 0, 255, 255])

        let set = try await Self.scene(.ids(["below", "top"])).png(scale: 1)
        #expect(set.map(\.board.id) == ["below", "top"])
        #expect(try set.map { try Self.pixelSize($0.data) } == [CGSize(width: 50, height: 50), CGSize(width: 100, height: 80)])
        #expect(try Self.centerPixel(set[1].data) == [255, 0, 0, 255])

        let all = try await Self.scene(.all).png(scale: 1)
        #expect(all.map(\.board.id) == ["top", "left", "below"])
        #expect(try Self.centerPixel(all[2].data) == [0, 255, 0, 255])
    }

    @Test("A board cut out of the document draws the same bytes as when the whole document is settled")
    func cutMatchesWholeDocument() async throws {
        let alone = try await Self.scene(.ids(["left"])).png(scale: 2)
        let whole = try await Self.scene(.all).png(scale: 2)
        #expect(alone.first?.data == whole.first { $0.board.id == "left" }?.data)
    }

    // MARK: - PDF

    @Test("PDF: one document, a page per board at the board's size")
    func pdf() async throws {
        #expect(try await Self.pageSizes(Self.scene(.first).pdf()) == [CGSize(width: 120, height: 60)])
        #expect(try await Self.pageSizes(Self.scene(.ids(["below", "top"])).pdf()) == [CGSize(width: 50, height: 50), CGSize(width: 100, height: 80)])
        #expect(try await Self.pageSizes(Self.scene(.all).pdf()).count == 3)
    }

    // MARK: - SVG

    @Test("SVG: one document per board, framed on its rect")
    func svg() async throws {
        let first = try await Self.scene(.first).svg()
        #expect(first.map(\.board.id) == ["left"])
        let text = try #require(String(data: first[0].data, encoding: .utf8))
        #expect(text.contains("<svg"))
        #expect(text.contains("viewBox=\"0 10 120 60\""))
        #expect(text.localizedCaseInsensitiveContains("#0000ff") || text.contains("rgb(0,0,255)"))

        #expect(try await Self.scene(.ids(["below", "top"])).svg().map(\.board.id) == ["below", "top"])
        #expect(try await Self.scene(.all).svg().count == 3)
    }
}
