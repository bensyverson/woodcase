//
//  PageRenderTests.swift
//  WoodcaseTests
//

import CoreGraphics
import Foundation
import Testing
@testable import Woodcase

/// The pictures of a document of several pages: each is one page's, and boards of other
/// pages, which share its coordinates, never show in it.
@Suite("Pages in rendering")
struct PageRenderTests {
    private static let size = CGSize(width: 520, height: 220)

    /// The color of one point of a rendered canvas, as `#rrggbbaa`.
    private static func color(of image: CGImage, x: Int, y: Int) throws -> String {
        let pixel = try #require(image.cropping(to: CGRect(x: x, y: y, width: 1, height: 1)))
        var bytes = [UInt8](repeating: 0, count: 4)
        let context = try #require(CGContext(
            data: &bytes, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        ))
        context.draw(pixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return "#" + bytes.map { String(format: "%02x", $0) }.joined()
    }

    private static func canvas(pageID: String?) throws -> CGImage {
        let (document, rects) = try PageSpaceFixture.settled()
        return try #require(PenRenderer.render(document, layoutRects: rects, size: size, pageID: pageID))
    }

    @Test("A whole-canvas render draws one page, the first unless another is named, with its connections alone")
    func onePage() throws {
        var image = try Self.canvas(pageID: nil)
        #expect(try Self.color(of: image, x: 75, y: 75) == "#ff0000ff")
        // `bluB1` of the second page covers this point there.
        #expect(try Self.color(of: image, x: 120, y: 75) == "#00000000")
        // The first page's own connection runs from `redA1` to `grnA2`.
        #expect(try Self.color(of: image, x: 150, y: 50) == "#000000ff")
        // The cross-page connection would drop from `redA1` towards the second page.
        #expect(try Self.color(of: image, x: 50, y: 105) == "#00000000")

        image = try Self.canvas(pageID: "pgTwo")
        #expect(try Self.color(of: image, x: 120, y: 75) == "#0000ffff")
        #expect(try Self.color(of: image, x: 25, y: 25) == "#00000000")
        #expect(try Self.color(of: image, x: 275, y: 100) == "#000000ff")
        #expect(try Self.color(of: image, x: 150, y: 50) == "#00000000")
    }

    @Test("A node on a later page renders alone")
    func laterPageNode() throws {
        let (document, rects) = try PageSpaceFixture.settled()
        let image = try #require(PenRenderer.render(
            document, layoutRects: rects, size: CGSize(width: 100, height: 100), rootNodeID: "bluB1"
        ))
        #expect(try Self.color(of: image, x: 75, y: 75) == "#0000ffff")
        #expect(try Self.color(of: image, x: 15, y: 15) == "#ffffffff")
    }

    @Test("A selection renders on its own page, and one spanning pages renders nothing")
    func multiRoot() throws {
        let (document, rects) = try PageSpaceFixture.settled()
        let bounds = PenRect(x: 0, y: 0, width: 520, height: 220)
        let image = try #require(PenRenderer.render(
            document, layoutRects: rects, rootNodeIDs: ["bluB1", "bluB3", "cnTwo"], bounds: bounds
        ))
        #expect(try Self.color(of: image, x: 120, y: 75) == "#0000ffff")
        #expect(try Self.color(of: image, x: 275, y: 100) == "#000000ff")

        #expect(PenCanvasRoot.resolve(["redA1", "bluB3"], in: document, layoutRects: rects).isEmpty)
        #expect(SVGExporter.data(document, layoutRects: rects, rootNodeIDs: ["redA1", "bluB3"]) == nil)
    }

    @Test("A node on a later page exports as SVG and as a PDF page")
    func vectorOutputs() throws {
        let (document, rects) = try PageSpaceFixture.settled()
        let rect = try #require(rects["bluB1"])
        let framed = try #require(SVGExporter.data(document, layoutRects: rects, rootNodeID: "bluB1", region: rect))
        #expect(String(decoding: framed, as: UTF8.self).contains("#0000ff"))
        let onCanvas = try #require(SVGExporter.string(document, layoutRects: rects, rootNodeIDs: ["bluB1", "cnTwo"]))
        #expect(onCanvas.contains("<image"))
        let page = try #require(PDFExporter.Page(frame: "bluB1", of: document, layoutRects: rects))
        let pdf = try PDFExporter.data(pages: [page])
        #expect(!pdf.isEmpty)
    }

    @Test("A shader on a later page's node is warned about")
    func shadersOnLaterPages() throws {
        let document = try PenParser.parse(Data(#"""
        {"version":"2.26","children":[
        {"type":"page","id":"pgOne","name":"Home"},
        {"type":"page","id":"pgTwo","name":"Parts","children":[
         {"type":"rectangle","id":"shade","width":5,"height":5,"fill":{"type":"shader","url":"a.glsl"}}]}]}
        """#.utf8))
        #expect(ShaderFills.diagnostic(in: document, node: "shade") != nil)
    }

    @Test("Images and fonts named on later pages are collected")
    func resourcesCoverEveryPage() throws {
        let document = try PenParser.parse(Data(#"""
        {"version":"2.26","children":[
        {"type":"page","id":"pgOne","name":"Home"},
        {"type":"page","id":"pgTwo","name":"Parts","children":[
         {"type":"rectangle","id":"pict1","width":5,"height":5,
          "fill":{"type":"image","url":"https://example.com/a.png"}},
         {"type":"text","id":"word1","content":"Hi","fontFamily":"Lobster"}]}]}
        """#.utf8))
        #expect(RemoteImageResolver.collectRemoteImageURLs(from: document) == ["https://example.com/a.png"])
        #expect(GoogleFontResolver.collectFontFamilies(from: document).contains("Lobster"))
        #expect(GoogleFontResolver.collectFontFaces(from: document).contains { $0.family == "Lobster" })
    }

    // MARK: - Boards

    private static func options() -> PenBoardRenderOptions {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("PageRenderTests-\(UUID().uuidString)")
        let fetcher = PenBoardRendererOfflineTests.RefusingFetcher()
        return PenBoardRenderOptions(
            network: .offline,
            fonts: GoogleFontResolver(cache: GoogleFontCache(rootDirectory: root.appendingPathComponent("fonts")), fetcher: fetcher),
            images: RemoteImageResolver(cache: RemoteImageCache(rootDirectory: root.appendingPathComponent("images")), fetcher: fetcher)
        )
    }

    private static func scene(_ selection: PenBoardSelection) async throws -> PenBoardScene {
        let source = try PenBoardSource(expanded: PageSpaceFixture.document())
        return await PenBoardRenderer.prepare(source, boards: selection, options: options())
    }

    @Test("Every board of every page is a board, page by page; the first is the first page's")
    func allBoards() async throws {
        let scene = try await Self.scene(.all)
        #expect(scene.boards.map(\.id) == ["redA1", "grnA2", "bluB1", "bluB2", "bluB3"])
        #expect(try scene.png(scale: 1).count == 5)
        #expect(scene.pdfPages().count == 5)
        #expect(scene.svg().count == 5)
        // In reading order the first page comes first, however high a later page's board sits.
        #expect(try await Self.scene(.first).boards.map(\.id) == ["redA1"])
    }

    @Test("Boards chosen by id come from any page, with their page's connections")
    func chosenBoards() async throws {
        let scene = try await Self.scene(.ids(["bluB3", "redA1"]))
        #expect(scene.boards.map(\.id) == ["bluB3", "redA1"])
        #expect(scene.processedDocument.pages.map { $0.children.map(\.id) } == [
            ["redA1", "cnOne", "cnCrs"], ["bluB3", "cnTwo"],
        ])
    }

    @Test("With no board on the first page, the first board is the next page's")
    func firstBoardOnLaterPage() async throws {
        var document = try PageSpaceFixture.document()
        document.pages[0].children = []
        let source = PenBoardSource(expanded: document)
        let scene = await PenBoardRenderer.prepare(source, boards: .first, options: Self.options())
        #expect(scene.boards.map(\.id) == ["bluB1"])
    }
}
