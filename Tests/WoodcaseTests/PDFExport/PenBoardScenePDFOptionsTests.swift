//
//  PenBoardScenePDFOptionsTests.swift
//  WoodcaseTests
//

import CoreGraphics
import Foundation
import Testing
import Woodcase

struct PenBoardScenePDFOptionsTests {
    private static func scene() throws -> PenBoardScene {
        let document = try PenParser.parse("""
        {"version": "2.17", "children": [
          {"type": "frame", "id": "left", "name": "Left", "x": 0, "y": 0, "width": 495, "height": 495},
          {"type": "frame", "id": "right", "name": "Right", "x": 600, "y": 0, "width": 495, "height": 495}
        ]}
        """)
        let rects = PenLayoutEngine.layout(document)
        let boards = try ["left", "right"].map { id in
            try PenBoardScene.Board(id: id, name: nil, rect: #require(rects[id]))
        }
        return PenBoardScene(processedDocument: document, layoutRects: rects, boards: boards)
    }

    /// Blurb's trim: 9 pt of bleed on the top, bottom and outside edge.
    private static func boxes(for board: PenBoardScene.Board) -> PDFExporter.PageBoxes {
        let x: CGFloat = board.id == "left" ? 9 : 0
        return PDFExporter.PageBoxes(
            trimBox: CGRect(x: x, y: 9, width: 486, height: 477),
            bleedBox: CGRect(x: 0, y: 0, width: 495, height: 495)
        )
    }

    @Test("A scene's PDF gives each board the boxes the caller names for it")
    func sceneBoxesPerBoard() throws {
        let data = try Self.scene().pdf(boxes: Self.boxes(for:))

        let pdf = try PDFReadBack.document(data)
        #expect(try PDFReadBack.box("TrimBox", ofPage: 1, in: pdf) == CGRect(x: 9, y: 9, width: 486, height: 477))
        #expect(try PDFReadBack.box("TrimBox", ofPage: 2, in: pdf) == CGRect(x: 0, y: 9, width: 486, height: 477))
        #expect(try PDFReadBack.box("BleedBox", ofPage: 2, in: pdf) == CGRect(x: 0, y: 0, width: 495, height: 495))
    }

    @Test("A scene's pages carry the boxes, for a caller that assembles its own PDF")
    func scenePagesCarryBoxes() throws {
        let pages = try Self.scene().pdfPages(boxes: Self.boxes(for:))
        #expect(pages.map(\.boxes.trimBox?.minX) == [9, 0])
    }

    @Test("A scene's PDF carries the document options")
    func sceneDocumentOptions() throws {
        let space = try #require(CGColorSpace(name: CGColorSpace.genericCMYK))
        let profile = try #require(space.copyICCData()) as Data
        let options = PDFExporter.DocumentOptions(
            title: "Book",
            outputIntent: PDFExporter.OutputIntent(
                iccProfile: profile, outputConditionIdentifier: "Custom", info: "Generic CMYK"
            ),
            pdfxVersion: .x3_2002, trapped: .false
        )

        let pdf = try PDFReadBack.document(Self.scene().pdf(options: options))

        #expect(try PDFReadBack.outputIntents(pdf).count == 1)
        #expect(try PDFReadBack.string("GTS_PDFXVersion", in: #require(pdf.info)) == "PDF/X-3:2002")
        // No boxes were asked for, but Quartz gives every page of a PDF/X-3 file a trim
        // box, the media box, as PDF/X requires one.
        #expect(try PDFReadBack.box("TrimBox", ofPage: 1, in: pdf) == CGRect(x: 0, y: 0, width: 495, height: 495))
        #expect(try PDFReadBack.box("BleedBox", ofPage: 1, in: pdf) == nil)
    }
}
