//
//  VariantPlacementFontTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A variants set that places an instance is measured in the faces the document
/// declares, so the instance lands where the set draws its variant.
///
/// Core Text registration is process-global, so each test makes a family of its own:
/// a copy of "Woodcase Declared Mono" under a name of the same length.
@MainActor
@Suite("Variant placement in declared fonts")
struct VariantPlacementFontTests {
    /// A document whose first variant is a text as wide as its face makes it, and an
    /// instance of the variant after it, in a directory holding the face's file.
    private static func editable(family word: String) throws -> (EditableDocument, [PenFontDeclaration]) {
        let fixture = try deferred(family: word)
        try fixture.data.write(to: fixture.file)
        return (fixture.editable, fixture.fonts)
    }

    /// The document of ``editable(family:)`` with its face's file not yet on disk: the
    /// font arrives when `install` runs, as a downloaded one does after the first read.
    struct Deferred {
        let editable: EditableDocument
        let fonts: [PenFontDeclaration]
        let file: URL
        let data: Data

        /// Writes the face's file and registers it, which moves the registry generation.
        func install() throws {
            try data.write(to: file)
            PenFontRegistry.registerFont(at: file)
        }
    }

    static func deferred(family word: String) throws -> Deferred {
        precondition(word.count == "Declared".count)
        let original = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fonts/WoodcaseDeclaredMono.ttf")
        var font = try Data(contentsOf: original)
        for encoding in [String.Encoding.ascii, .utf16BigEndian] {
            let old = try #require("Declared".data(using: encoding))
            let new = try #require(word.data(using: encoding))
            while let range = font.range(of: old) {
                font.replaceSubrange(range, with: new)
            }
        }
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("VariantPlacementFontTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent("face.ttf")

        let family = "Woodcase \(word) Mono"
        let json = #"{"version":"2.26","children":[{"type":"page","id":"page","name":"Page 1","children":["#
            + #"{"type":"variants","id":"set01","reusable":{"s":["a","b"]},"gap":10,"children":["#
            + #"{"type":"text","id":"va","reusable":{"s":"a"},"content":"iiiiiiiiiiiiiiiiiiii","fontFamily":"\#(family)","fontSize":20},"#
            + #"{"type":"rectangle","id":"vb","reusable":{"s":"b"},"width":50,"height":30}]},"#
            + #"{"type":"ref","id":"inst1","ref":"set01","variant":{"s":"b"}}]}]}"#
        let editable = try EditableDocument(from: PenParser.parse(Data(json.utf8)))
        editable.readContext = PenReadContext(sourceURL: directory.appendingPathComponent("doc.pen"))
        return Deferred(
            editable: editable, fonts: [PenFontDeclaration(name: family, url: "face.ttf")], file: file, data: font
        )
    }

    @Test("A settle places the instance where the set draws its variant, in the declared face")
    func wholeSettle() throws {
        let (editable, fonts) = try Self.editable(family: "Settling")
        editable.fonts = fonts
        let settled = SettledTree(document: editable, theme: [:])
        let variant = try #require(settled.rects["vb"])
        #expect(variant.x > 200, "the declared face is not the one measured: \(variant.x)")
        #expect(settled.rects["inst1/vb"]?.x == variant.x)
    }

    @Test("A settle that lays out roots alone places it in the declared face too")
    func reusingSettle() throws {
        let (editable, fonts) = try Self.editable(family: "Reusable")
        editable.fonts = fonts
        let settled = SettledTree(document: editable, theme: [:], textSizes: TextSizeCache(), reusing: nil)
        let variant = try #require(settled.rects["vb"])
        #expect(variant.x > 200, "the declared face is not the one measured: \(variant.x)")
        #expect(settled.rects["inst1/vb"]?.x == variant.x)
    }

    @Test("A cached expansion follows a write of the declared fonts")
    func declaredLater() throws {
        let (editable, fonts) = try Self.editable(family: "Arriving")
        let before = try #require(editable.expandRef(nodeID: "inst1").expandedNode.common.x?.literalValue)
        try editable.apply(.setDocumentProperties(.init(properties: [
            "fonts": .array([.dictionary(["name": .string(fonts[0].name), "url": .string("face.ttf")])]),
        ])))
        let after = try #require(editable.expandRef(nodeID: "inst1").expandedNode.common.x?.literalValue)
        #expect(before < 200)
        #expect(after > 200)
    }

    @Test("A cached expansion follows a font that arrives after it was made")
    func fontArrivesAfterExpansion() throws {
        let fixture = try Self.deferred(family: "Delivery")
        fixture.editable.fonts = fixture.fonts
        let before = try #require(fixture.editable.expandRef(nodeID: "inst1").expandedNode.common.x?.literalValue)
        try fixture.install()
        let after = try #require(fixture.editable.expandRef(nodeID: "inst1").expandedNode.common.x?.literalValue)
        #expect(before < 200)
        #expect(after > 200, "the cached expansion outlived the font registry's generation: \(after)")
    }
}
