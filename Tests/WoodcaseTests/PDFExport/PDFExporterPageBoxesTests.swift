//
//  PDFExporterPageBoxesTests.swift
//  WoodcaseTests
//

import CoreGraphics
import Foundation
import Testing
import Woodcase

struct PDFExporterPageBoxesTests {
    /// Blurb's square page: 495 pt with 9 pt of bleed on the top, bottom and outside
    /// edge and none at the binding, so the trim sits against the binding side.
    private static let side: CGFloat = 495
    private static let bleed: CGFloat = 9

    @Test("A left and a right page each keep their own trim and bleed boxes")
    func boxesPerPage() throws {
        let media = CGRect(x: 0, y: 0, width: Self.side, height: Self.side)
        // A left page binds on its right edge; a right page on its left.
        let leftTrim = CGRect(x: Self.bleed, y: Self.bleed, width: 486, height: 477)
        let rightTrim = CGRect(x: 0, y: Self.bleed, width: 486, height: 477)
        let pages = [
            PDFExporter.Page(
                width: Self.side, height: Self.side,
                boxes: PDFExporter.PageBoxes(trimBox: leftTrim, bleedBox: media)
            ) { _ in },
            PDFExporter.Page(
                width: Self.side, height: Self.side,
                boxes: PDFExporter.PageBoxes(trimBox: rightTrim, bleedBox: media)
            ) { _ in },
        ]

        let pdf = try PDFReadBack.document(PDFExporter.data(pages: pages))

        #expect(try PDFReadBack.box("TrimBox", ofPage: 1, in: pdf) == CGRect(x: 9, y: 9, width: 486, height: 477))
        #expect(try PDFReadBack.box("TrimBox", ofPage: 2, in: pdf) == CGRect(x: 0, y: 9, width: 486, height: 477))
        #expect(try PDFReadBack.box("BleedBox", ofPage: 1, in: pdf) == media)
        #expect(try PDFReadBack.box("BleedBox", ofPage: 2, in: pdf) == media)
        #expect(try PDFReadBack.box("MediaBox", ofPage: 1, in: pdf) == media, "the media box still holds")
        #expect(pdf.page(at: 2)?.getBoxRect(.trimBox) == CGRect(x: 0, y: 9, width: 486, height: 477))
    }

    @Test("Boxes are given from the page's top left, like its drawing, and written in PDF space")
    func boxesFlipToPDFSpace() throws {
        let page = PDFExporter.Page(
            width: 100, height: 200,
            boxes: PDFExporter.PageBoxes(
                trimBox: CGRect(x: 10, y: 20, width: 50, height: 60),
                bleedBox: CGRect(x: 5, y: 15, width: 60, height: 70),
                artBox: CGRect(x: 20, y: 30, width: 30, height: 40)
            )
        ) { _ in }

        let pdf = try PDFReadBack.document(PDFExporter.data(pages: [page]))

        #expect(try PDFReadBack.box("TrimBox", ofPage: 1, in: pdf) == CGRect(x: 10, y: 120, width: 50, height: 60))
        #expect(try PDFReadBack.box("BleedBox", ofPage: 1, in: pdf) == CGRect(x: 5, y: 115, width: 60, height: 70))
        #expect(try PDFReadBack.box("ArtBox", ofPage: 1, in: pdf) == CGRect(x: 20, y: 130, width: 30, height: 40))
    }

    @Test("A page with no boxes writes only its media box")
    func noBoxesByDefault() throws {
        let pages = [
            PDFExporter.Page(width: 100, height: 100) { _ in },
            PDFExporter.Page(
                width: 100, height: 100,
                boxes: PDFExporter.PageBoxes(trimBox: CGRect(x: 0, y: 0, width: 90, height: 90))
            ) { _ in },
        ]

        let pdf = try PDFReadBack.document(PDFExporter.data(pages: pages))

        #expect(try PDFReadBack.box("TrimBox", ofPage: 1, in: pdf) == nil)
        #expect(try PDFReadBack.box("BleedBox", ofPage: 1, in: pdf) == nil)
        #expect(try PDFReadBack.box("ArtBox", ofPage: 1, in: pdf) == nil)
        #expect(try PDFReadBack.box("MediaBox", ofPage: 1, in: pdf) == CGRect(x: 0, y: 0, width: 100, height: 100))
        #expect(try PDFReadBack.box("TrimBox", ofPage: 2, in: pdf) == CGRect(x: 0, y: 10, width: 90, height: 90))
        #expect(try PDFReadBack.box("BleedBox", ofPage: 2, in: pdf) == nil, "only the boxes given are written")
    }

    @Test("Boxes set on a page after it is made are written, so a scene's pages can take them")
    func boxesAreMutable() throws {
        var page = PDFExporter.Page(width: 100, height: 100) { _ in }
        page.boxes.trimBox = CGRect(x: 0, y: 0, width: 50, height: 100)

        let pdf = try PDFReadBack.document(PDFExporter.data(pages: [page]))

        #expect(try PDFReadBack.box("TrimBox", ofPage: 1, in: pdf) == CGRect(x: 0, y: 0, width: 50, height: 100))
    }

    @Test("A page still draws, flipped to its top left, when it has boxes")
    func drawingIsUnchangedByBoxes() throws {
        let page = PDFExporter.Page(
            width: 100, height: 100,
            boxes: PDFExporter.PageBoxes(trimBox: CGRect(x: 10, y: 10, width: 80, height: 80))
        ) { context in
            context.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: 100, height: 50))
        }

        let pdf = try PDFReadBack.document(PDFExporter.data(pages: [page]))
        let pdfPage = try #require(pdf.page(at: 1))
        let bitmap = try #require(CGContext(
            data: nil, width: 100, height: 100, bitsPerComponent: 8, bytesPerRow: 400,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        bitmap.drawPDFPage(pdfPage)
        let bytes = try #require(bitmap.data).assumingMemoryBound(to: UInt8.self)
        // A bitmap context's memory starts at the top row.
        let top = 25 * 400 + 50 * 4
        let bottom = 75 * 400 + 50 * 4
        #expect(bytes[top] == 255 && bytes[top + 3] == 255, "the top half is red")
        #expect(bytes[bottom + 3] == 0, "the bottom half is empty")
    }
}
