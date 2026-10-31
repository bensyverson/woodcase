//
//  PenBoardRendererOfflineTests.swift
//  WoodcaseTests
//

import CoreGraphics
import Foundation
import ImageIO
import os
import Testing
@testable import Woodcase

/// ``PenNetworkAccess/offline`` never reaches the network and still draws: text in the
/// fallback font, an undownloaded remote image as the loading gray (leaf NNocVP,
/// criterion o2z).
///
/// ``RemoteDataFetching`` is the library's one networking seam (both resolvers fetch
/// through it and nothing else does), so a fetcher that records every request and refuses
/// it sees any request a render makes. The online run of the same document is the
/// control: it shows the document does ask for a font and an image when it may.
@Suite("Board renderer offline")
struct PenBoardRendererOfflineTests {
    /// Records every URL it is asked for and refuses each one.
    final class RefusingFetcher: RemoteDataFetching {
        private let asked = OSAllocatedUnfairLock<[String]>(initialState: [])

        /// Every URL asked for, in order.
        var requests: [String] {
            asked.withLock { $0 }
        }

        func fetch(url: URL) async throws -> Data {
            asked.withLock { $0.append(url.absoluteString) }
            throw RemoteFetchError.httpError(statusCode: 404)
        }
    }

    /// A white 200×100 board: "Hello" in a family no machine has, at the left, and a
    /// remote image fill on an 80×80 rectangle at (110, 10).
    static let document = """
    {"version": "2.20", "children": [
      {"type": "frame", "id": "board", "x": 0, "y": 0, "width": 200, "height": 100, "layout": "none", "fill": "#FFFFFF", "children": [
        {"type": "text", "id": "hello", "x": 10, "y": 30, "content": "Hello", "fontFamily": "NNocVP Missing Sans", "fontSize": 32, "fill": "#000000"},
        {"type": "rectangle", "id": "photo", "x": 110, "y": 10, "width": 80, "height": 80,
         "fill": {"type": "image", "url": "https://images.example.com/nnocvp.png", "mode": "stretch"}}
      ]}
    ]}
    """

    /// Renders the board to RGBA pixels at scale 1 and returns them with the fetcher.
    private static func render(_ network: PenNetworkAccess) async throws -> (pixels: [UInt8], requests: [String]) {
        let fetcher = RefusingFetcher()
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("PenBoardRendererOfflineTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let options = PenBoardRenderOptions(
            network: network,
            fonts: GoogleFontResolver(cache: GoogleFontCache(rootDirectory: root.appendingPathComponent("fonts")), fetcher: fetcher),
            images: RemoteImageResolver(cache: RemoteImageCache(rootDirectory: root.appendingPathComponent("images")), fetcher: fetcher)
        )
        let source = try PenBoardSource(expanded: PenParser.parse(Data(document.utf8)))
        let scene = await PenBoardRenderer.prepare(source, boards: .first, options: options, diagnostics: PenDiagnosticCollector())
        let png = try #require(try scene.png(scale: 1).first?.data)
        let image = try #require(CGImageSourceCreateWithData(png as CFData, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) })
        var pixels = [UInt8](repeating: 0, count: 200 * 100 * 4)
        let context = try #require(CGContext(
            data: &pixels, width: 200, height: 100, bitsPerComponent: 8, bytesPerRow: 200 * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.draw(image, in: CGRect(x: 0, y: 0, width: 200, height: 100))
        return (pixels, fetcher.requests)
    }

    /// The red channel at (`x`, `y`), top-left origin.
    private static func red(_ pixels: [UInt8], _ x: Int, _ y: Int) -> UInt8 {
        pixels[(y * 200 + x) * 4]
    }

    @Test("Offline makes no request, for the missing font or the remote image")
    func offlineMakesNoRequest() async throws {
        #expect(try await Self.render(.offline).requests.isEmpty)
    }

    @Test("Online, the same document asks for both — the control that shows the offline test can fail")
    func onlineAsksForFontAndImage() async throws {
        let requests = try await Self.render(.online).requests
        #expect(requests.contains("https://images.example.com/nnocvp.png"))
        #expect(requests.contains { $0.contains("githubusercontent.com/google/fonts") })
    }

    @Test("Offline still draws the text, in the fallback font")
    func offlineDrawsText() async throws {
        let pixels = try await Self.render(.offline).pixels
        let dark = (0 ..< 100).reduce(0) { count, x in
            count + (20 ..< 80).count { y in Self.red(pixels, x, y) < 128 }
        }
        #expect(dark > 50, "the text area is blank: \(dark) dark pixels")
    }

    @Test("Offline draws the undownloaded image as the loading gray")
    func offlineDrawsThePlaceholder() async throws {
        let pixels = try await Self.render(.offline).pixels
        // #80808033 over white is about #E6E6E6; the board around it stays white.
        #expect((220 ... 240).contains(Self.red(pixels, 150, 50)))
        #expect(Self.red(pixels, 105, 50) == 255)
    }
}
