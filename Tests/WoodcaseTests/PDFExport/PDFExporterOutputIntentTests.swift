//
//  PDFExporterOutputIntentTests.swift
//  WoodcaseTests
//

import CoreGraphics
import Foundation
import Testing
import Woodcase

struct PDFExporterOutputIntentTests {
    /// A real CMYK profile small enough to build in a test; Blurb's own is 3.4 MB.
    private static func cmykProfile() throws -> Data {
        let space = try #require(CGColorSpace(name: CGColorSpace.genericCMYK))
        return try #require(space.copyICCData()) as Data
    }

    private static func intent() throws -> PDFExporter.OutputIntent {
        try PDFExporter.OutputIntent(
            iccProfile: cmykProfile(),
            outputConditionIdentifier: "CGATS21_CRPC1",
            info: "Generic CMYK stand-in for a printer's profile"
        )
    }

    private static var page: PDFExporter.Page {
        PDFExporter.Page(width: 100, height: 100) { _ in }
    }

    @Test("The output intent is written to the catalog with its profile embedded")
    func outputIntentIsWritten() throws {
        let profile = try Self.cmykProfile()
        let options = try PDFExporter.DocumentOptions(outputIntent: Self.intent())

        let pdf = try PDFReadBack.document(PDFExporter.data(pages: [Self.page], options: options))

        let intents = try PDFReadBack.outputIntents(pdf)
        try #require(intents.count == 1)
        let intent = intents[0]
        #expect(PDFReadBack.name("Type", in: intent) == "OutputIntent")
        #expect(PDFReadBack.name("S", in: intent) == "GTS_PDFX")
        #expect(PDFReadBack.string("OutputConditionIdentifier", in: intent) == "CGATS21_CRPC1")
        #expect(PDFReadBack.string("Info", in: intent) == "Generic CMYK stand-in for a printer's profile")
        let embedded = try #require(PDFReadBack.stream("DestOutputProfile", in: intent))
        #expect(embedded.data == profile, "the profile's bytes are embedded unchanged")
        #expect(embedded.dictionary.flatMap { PDFReadBack.integer("N", in: $0) } == 4)
    }

    @Test("A PDF/X-3 file gives a page without a trim box the media box as its trim")
    func pdfxImpliesTrimBox() throws {
        let pages = [
            PDFExporter.Page(width: 100, height: 200) { _ in },
            PDFExporter.Page(
                width: 100, height: 200,
                boxes: PDFExporter.PageBoxes(trimBox: CGRect(x: 0, y: 0, width: 90, height: 200))
            ) { _ in },
        ]
        let pdfx = try PDFExporter.DocumentOptions(outputIntent: Self.intent(), pdfxVersion: .x3_2002)
        let intentOnly = try PDFExporter.DocumentOptions(outputIntent: Self.intent())

        let marked = try PDFReadBack.document(PDFExporter.data(pages: pages, options: pdfx))
        let unmarked = try PDFReadBack.document(PDFExporter.data(pages: pages, options: intentOnly))

        // Pins Quartz (macOS 27): given an output intent and GTS_PDFXVersion
        // "PDF/X-3:2002", it fills in the trim box PDF/X requires. A page given one keeps
        // its own, and an intent without the marker adds nothing.
        #expect(try PDFReadBack.box("TrimBox", ofPage: 1, in: marked) == CGRect(x: 0, y: 0, width: 100, height: 200))
        #expect(try PDFReadBack.box("TrimBox", ofPage: 2, in: marked) == CGRect(x: 0, y: 0, width: 90, height: 200))
        #expect(try PDFReadBack.box("TrimBox", ofPage: 1, in: unmarked) == nil)
    }

    @Test("Without an output intent the catalog has none")
    func noOutputIntentByDefault() throws {
        let pdf = try PDFReadBack.document(PDFExporter.data(pages: [Self.page]))
        #expect(try PDFReadBack.outputIntents(pdf).isEmpty)
    }

    @Test("Bytes that are not an ICC profile are refused, not silently dropped")
    func invalidProfileIsRefused() throws {
        let intent = PDFExporter.OutputIntent(
            iccProfile: Data("not a profile".utf8), outputConditionIdentifier: "Custom", info: "Custom"
        )
        #expect(throws: PDFExporter.ExportError.invalidICCProfile) {
            try PDFExporter.data(pages: [Self.page], options: PDFExporter.DocumentOptions(outputIntent: intent))
        }
        // A good profile still exports.
        #expect(try PDFExporter.data(pages: [Self.page], options: PDFExporter.DocumentOptions(outputIntent: Self.intent())).isEmpty == false)
    }

    @Test("The PDF/X marker writes GTS_PDFXVersion and Trapped to the document info")
    func pdfxMarkerIsWritten() throws {
        let options = try PDFExporter.DocumentOptions(
            title: "Train Book", outputIntent: Self.intent(), pdfxVersion: .x3_2002, trapped: .false
        )

        let data = try PDFExporter.data(pages: [Self.page], options: options)
        let pdf = try PDFReadBack.document(data)

        let info = try #require(pdf.info)
        #expect(PDFReadBack.string("GTS_PDFXVersion", in: info) == "PDF/X-3:2002")
        #expect(PDFReadBack.name("Trapped", in: info) == "False", "a name, as PDF/X requires, not a string")
        #expect(PDFReadBack.string("Title", in: info) == "Train Book")
        #expect(String(decoding: data.prefix(8), as: UTF8.self) == "%PDF-1.3", "PDF/X-3:2002 is based on PDF 1.3")
    }

    @Test("A transparency layer makes Quartz drop the PDF/X marker and raise the version to 1.4")
    func transparencyLayerDropsMarker() throws {
        let options = try PDFExporter.DocumentOptions(
            title: "Train Book", outputIntent: Self.intent(), pdfxVersion: .x3_2002, trapped: .false
        )
        // What the renderer draws for a node with an opacity below 1.
        let layered = PDFExporter.Page(width: 100, height: 100) { context in
            context.setAlpha(0.5)
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            context.fill(CGRect(x: 0, y: 0, width: 50, height: 50))
            context.endTransparencyLayer()
        }

        let data = try PDFExporter.data(pages: [Self.page, layered, Self.page], options: options)
        let pdf = try PDFReadBack.document(data)

        // Pins Quartz (macOS 27): the marker is dropped, the catalog says 1.4 over the
        // 1.3 header, and only the pages before the layer got the implied trim box.
        let info = try #require(pdf.info)
        #expect(PDFReadBack.string("GTS_PDFXVersion", in: info) == nil)
        #expect(PDFReadBack.name("Trapped", in: info) == nil)
        #expect(try PDFReadBack.name("Version", in: #require(pdf.catalog)) == "1.4")
        #expect(try PDFReadBack.outputIntents(pdf).count == 1, "the intent itself stays")
        #expect(try PDFReadBack.box("TrimBox", ofPage: 1, in: pdf) != nil)
        #expect(try PDFReadBack.box("TrimBox", ofPage: 3, in: pdf) == nil)
    }

    @Test("Quartz writes the PDF/X marker only beside an output intent")
    func markerNeedsOutputIntent() throws {
        let options = PDFExporter.DocumentOptions(pdfxVersion: .x3_2002, trapped: .false)

        let pdf = try PDFReadBack.document(PDFExporter.data(pages: [Self.page], options: options))

        let info = try #require(pdf.info)
        #expect(PDFReadBack.string("GTS_PDFXVersion", in: info) == nil)
        #expect(PDFReadBack.name("Trapped", in: info) == nil)
    }

    @Test("In a PDF/X file Quartz keeps a trim box over an art box, and adds no trim to an art-boxed page")
    func pdfxTrimOrArt() throws {
        let box = CGRect(x: 10, y: 10, width: 80, height: 80)
        let pages = [
            PDFExporter.Page(width: 100, height: 100, boxes: PDFExporter.PageBoxes(trimBox: box, artBox: box)) { _ in },
            PDFExporter.Page(width: 100, height: 100, boxes: PDFExporter.PageBoxes(artBox: box)) { _ in },
        ]
        let options = try PDFExporter.DocumentOptions(outputIntent: Self.intent(), pdfxVersion: .x3_2002)

        let pdf = try PDFReadBack.document(PDFExporter.data(pages: pages, options: options))

        #expect(try PDFReadBack.box("TrimBox", ofPage: 1, in: pdf) == box)
        #expect(try PDFReadBack.box("ArtBox", ofPage: 1, in: pdf) == nil, "PDF/X allows one or the other")
        #expect(try PDFReadBack.box("TrimBox", ofPage: 2, in: pdf) == nil)
        #expect(try PDFReadBack.box("ArtBox", ofPage: 2, in: pdf) == box)
    }

    @Test("Without the marker the info has no PDF/X keys")
    func noMarkerByDefault() throws {
        let options = try PDFExporter.DocumentOptions(outputIntent: Self.intent())

        let pdf = try PDFReadBack.document(PDFExporter.data(pages: [Self.page], options: options))

        let info = try #require(pdf.info)
        #expect(PDFReadBack.string("GTS_PDFXVersion", in: info) == nil)
        #expect(PDFReadBack.name("Trapped", in: info) == nil)
        #expect(PDFReadBack.string("Title", in: info) == nil)
    }

    @Test("Every key of the intent is written beside an embedded profile")
    func everyKeyWithProfile() throws {
        let withProfile = try PDFExporter.OutputIntent(
            iccProfile: Self.cmykProfile(), outputConditionIdentifier: "CGATS21_CRPC1",
            outputCondition: "GRACoL 2006 Coated", registryName: "http://www.color.org", info: "GRACoL"
        )

        let pdf = try PDFReadBack.document(PDFExporter.data(
            pages: [Self.page], options: PDFExporter.DocumentOptions(outputIntent: withProfile)
        ))

        let intent = try #require(PDFReadBack.outputIntents(pdf).first)
        #expect(PDFReadBack.string("OutputCondition", in: intent) == "GRACoL 2006 Coated")
        #expect(PDFReadBack.string("RegistryName", in: intent) == "http://www.color.org")
        #expect(PDFReadBack.string("OutputConditionIdentifier", in: intent) == "CGATS21_CRPC1")
        #expect(PDFReadBack.string("Info", in: intent) == "GRACoL")
        #expect(PDFReadBack.stream("DestOutputProfile", in: intent) != nil)
    }

    @Test("An intent naming a registered condition without a profile writes the condition and registry")
    func registeredConditionWithoutProfile() throws {
        let registered = PDFExporter.OutputIntent(
            iccProfile: nil, outputConditionIdentifier: "CGATS21_CRPC1",
            outputCondition: "GRACoL 2006 Coated", registryName: "http://www.color.org"
        )

        let pdf = try PDFReadBack.document(PDFExporter.data(
            pages: [Self.page], options: PDFExporter.DocumentOptions(outputIntent: registered)
        ))

        let intent = try #require(PDFReadBack.outputIntents(pdf).first)
        #expect(PDFReadBack.name("S", in: intent) == "GTS_PDFX")
        #expect(PDFReadBack.string("OutputCondition", in: intent) == "GRACoL 2006 Coated")
        #expect(PDFReadBack.string("RegistryName", in: intent) == "http://www.color.org")
        #expect(PDFReadBack.stream("DestOutputProfile", in: intent) == nil)
    }
}
