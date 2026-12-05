//
//  DocumentLinterTextSizeIgnoredTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// `text-size-ignored`: an `auto` text that writes a `width` or `height`, which Pen does not
/// lay it out by — it sets the text at its own size, one line per paragraph (Ben's ruling,
/// 2026-12-05).
@MainActor
struct DocumentLinterTextSizeIgnoredTests {
    private func text(_ id: String, width: PenSizing? = nil, height: PenSizing? = nil, growth: PenTextGrowth? = nil) -> PenNode {
        PenNode(
            id: id,
            common: PenNodeCommon(name: id),
            kind: .text(PenNode.TextData(
                width: width, height: height, content: .literal("Fixed width but auto growth"),
                textGrowth: growth, fontSize: .literal(13), fills: .single(.shorthand("#000000"))
            ))
        )
    }

    /// A 400 × 400 column holding `children`.
    private func board(_ children: [PenNode]) -> EditableDocument {
        EditableDocument(from: PenDocument(children: [
            PenNode(
                id: "Brd01",
                common: PenNodeCommon(name: "Board", x: .literal(0), y: .literal(0)),
                kind: .frame(PenNode.FrameData(
                    width: .fixed(400), height: .fixed(400), layout: .vertical, children: children
                ))
            ),
        ]))
    }

    private func findings(_ document: EditableDocument) throws -> [LintFinding] {
        try DocumentLinter.findings(in: document).filter { $0.check == .textSizeIgnored }
    }

    @Test("The check is a warning, and its id is text-size-ignored")
    func checkIsAWarning() {
        #expect(LintCheck.textSizeIgnored.rawValue == "text-size-ignored")
        #expect(LintCheck.textSizeIgnored.severity == .warning)
        #expect(!LintCheck.textSizeIgnored.summary.isEmpty)
    }

    @Test("An auto text's fixed width is named, with fixed-width growth as the way to wrap at it")
    func ignoredWidth() throws {
        let found = try findings(board([text("Tfx", width: .fixed(60))]))
        #expect(found.count == 1)
        let finding = try #require(found.first)
        #expect(finding.nodeID == "Tfx")
        #expect(finding.message.contains("kind.width=60"), "\(finding.message)")
        #expect(finding.message.contains("does not take effect"), "\(finding.message)")
        #expect(finding.message.contains("`woodcase set <file> Tfx kind.textGrowth=fixed-width`"), "\(finding.message)")
        #expect(finding.message.contains("kind.width=null"), "\(finding.message)")
    }

    @Test("A fill_container width and a fixed height are both named")
    func ignoredFillAndHeight() throws {
        let found = try findings(board([text("Tfc", width: .fillContainer(fallback: nil), height: .fixed(50))]))
        let finding = try #require(found.first)
        #expect(found.count == 1)
        #expect(finding.message.contains("kind.width=fill_container"), "\(finding.message)")
        #expect(finding.message.contains("kind.height=50"), "\(finding.message)")
        #expect(finding.message.contains("kind.textGrowth=fixed-width-height"), "\(finding.message)")
    }

    @Test("An ignored fill_container is said to still take a fill's share from the text's siblings; a number is not")
    func ignoredFillStillShares() throws {
        let fill = try #require(try findings(board([text("Tfc", width: .fillContainer(fallback: nil))])).first)
        #expect(fill.message.contains("still counts kind.width=fill_container as a fill"), "\(fill.message)")
        let number = try #require(try findings(board([text("Tfx", width: .fixed(60))])).first)
        #expect(!number.message.contains("still counts"), "\(number.message)")
    }

    @Test("A height alone points at a fixed box, which needs a width too")
    func ignoredHeightAlone() throws {
        let finding = try #require(try findings(board([text("Th", height: .fixed(50))])).first)
        #expect(finding.message.contains("kind.height=50"), "\(finding.message)")
        #expect(finding.message.contains("kind.textGrowth=fixed-width-height kind.width=<value>"), "\(finding.message)")
        #expect(finding.message.contains("kind.height=null"), "\(finding.message)")
    }

    @Test("A fixed-width text's height is named, with fixed-width-height as the way to hold it")
    func ignoredFixedWidthHeight() throws {
        let found = try findings(board([text("Tfw", width: .fixed(100), height: .fixed(10), growth: .fixedWidth)]))
        #expect(found.count == 1)
        let message = try #require(found.first?.message)
        #expect(message.contains("kind.height=10"), "\(message)")
        #expect(!message.contains("kind.width="), "\(message)")
        #expect(message.contains("fixed-width"), "\(message)")
        #expect(message.contains("`woodcase set <file> Tfw kind.textGrowth=fixed-width-height` to hold it to that height"), "\(message)")
        #expect(message.contains("`woodcase set <file> Tfw kind.height=null`"), "\(message)")
    }

    @Test("Explicit auto growth is the same as absent")
    func explicitAuto() throws {
        #expect(try findings(board([text("T", width: .fixed(60), growth: .auto)])).count == 1)
    }

    @Test("Of a board's texts only the auto one with a size is named: not a fixed growth, a bare fit_content, or no size")
    func onlyTheIgnored() throws {
        let document = board([
            text("Ignored", width: .fixed(60)),
            text("Wide", width: .fixed(60), growth: .fixedWidth),
            text("Boxed", width: .fixed(60), height: .fixed(40), growth: .fixedWidthHeight),
            text("Fit", width: .fitContent(fallback: nil), height: .fitContent(fallback: nil)),
            text("Free"),
        ])
        #expect(try findings(document).map(\.nodeID) == ["Ignored"])
    }

    @Test("An instance's override that writes a width onto an auto text is named on that text, with an override to write")
    func instanceOverride() throws {
        let document = try EditableDocument(from: PenParser.parse("""
        {"version": "2.26", "children": [
          {"type": "frame", "id": "Crd01", "name": "Card", "reusable": true, "x": 0, "y": 0, "width": 200, "height": 40,
           "children": [{"type": "text", "id": "Ttl01", "name": "Title", "content": "Title", "fill": "#000000"}]},
          {"type": "ref", "id": "Ins01", "name": "First", "ref": "Crd01", "x": 0, "y": 100,
           "descendants": {"Ttl01": {"width": 120}}}
        ]}
        """))
        let found = try findings(document)
        #expect(found.map(\.nodeID) == ["Ins01/Ttl01"])
        let message = try #require(found.first?.message)
        #expect(message.contains("`woodcase override <file> Ins01/Ttl01 textGrowth=fixed-width`"), "\(message)")
        #expect(message.contains("--unset width"), "\(message)")
        let forWrite = DocumentLinter.textSizeIgnoredFinding(instance: "Ins01", descendantKey: "Ttl01", in: document)
        #expect(forWrite?.message == message)
    }

    @Test("The one-node finding a write reports reads as lint's")
    func findingForAWrite() throws {
        let document = board([text("Tfx", width: .fixed(60)), text("Free")])
        let finding = try #require(DocumentLinter.textSizeIgnoredFinding(nodeID: "Tfx", in: document))
        #expect(finding.check == .textSizeIgnored)
        #expect(try finding.message == (findings(document).first?.message))
        #expect(DocumentLinter.textSizeIgnoredFinding(nodeID: "Free", in: document) == nil)
    }
}
