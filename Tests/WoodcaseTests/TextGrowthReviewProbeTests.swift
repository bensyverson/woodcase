//
//  TextGrowthReviewProbeTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Review probes for commit 01613bac (a text's growth decides whether its size takes
/// effect). Each figure is Pen 0.3.22's, from `scripts/pen-oracle` on the probe file the
/// test builds.
@MainActor
struct TextGrowthReviewProbeTests {
    init() {
        TestFontRegistration.registerTestFonts()
    }

    private func text(_ id: String, _ content: String, width: PenSizing? = nil, height: PenSizing? = nil, growth: PenTextGrowth? = nil) -> PenNode {
        PenNode(id: id, common: PenNodeCommon(), kind: .text(PenNode.TextData(
            width: width, height: height, content: .literal(content), textGrowth: growth,
            fontFamily: .literal("IBM Plex Sans"), fontSize: .literal(13)
        )))
    }

    private func rectangle(_ id: String, width: PenSizing, height: PenSizing) -> PenNode {
        PenNode(id: id, common: PenNodeCommon(), kind: .rectangle(PenNode.RectangleData(width: width, height: height)))
    }

    private func frame(
        _ id: String, width: PenSizing?, height: PenSizing?, layout: PenLayoutDirection, _ children: [PenNode]
    ) -> PenDocument {
        PenDocument(version: "2.26", children: [
            PenNode(id: id, common: PenNodeCommon(), kind: .frame(PenNode.FrameData(
                width: width, height: height, layout: layout, children: children
            ))),
        ])
    }

    // MARK: - Layout: an ignored fill_container still counts as a fill to the parent

    @Test("An auto text's fill_container width still takes a fill's share of a row, though the text is drawn at its own size")
    func ignoredFillTakesAShare() throws {
        // Pen 0.3.22: D1a 175 wide, D1t at x 175 and 45 wide, D1b at x 220.
        let rects = PenLayoutEngine.layout(frame("D1", width: .fixed(400), height: .fixed(60), layout: .horizontal, [
            rectangle("D1a", width: .fillContainer(fallback: nil), height: .fixed(40)),
            text("D1t", "Auto fill", width: .fillContainer(fallback: nil)),
            rectangle("D1b", width: .fixed(50), height: .fixed(40)),
        ]))
        #expect(try #require(rects["D1a"]).width == 175)
        #expect(try #require(rects["D1t"]).x == 175)
        #expect(try #require(rects["D1b"]).x == 220)
    }

    @Test("A fit_content row leaves out an auto text whose width is fill_container, as it leaves out any fill")
    func ignoredFillLeftOutOfFitParent() throws {
        // Pen 0.3.22: D3 50 wide (the text, 99 wide, overflows it).
        let rects = PenLayoutEngine.layout(frame("D3", width: nil, height: nil, layout: .horizontal, [
            text("D3t", "Auto fill in fit row", width: .fillContainer(fallback: nil)),
            rectangle("D3a", width: .fixed(50), height: .fixed(20)),
        ]))
        #expect(try #require(rects["D3"]).width == 50)
        #expect(try #require(rects["D3t"]).width == 99)
    }

    @Test("A fit_content column leaves out a fixed-width text whose height is fill_container")
    func ignoredFillHeightLeftOutOfFitParent() throws {
        // Pen 0.3.22: D8 30 tall, D8t 51 tall.
        let rects = PenLayoutEngine.layout(frame("D8", width: nil, height: nil, layout: .vertical, [
            text("D8t", "fixed-width fill height in fit column", width: .fixed(90), height: .fillContainer(fallback: nil), growth: .fixedWidth),
            rectangle("D8a", width: .fixed(20), height: .fixed(30)),
        ]))
        #expect(try #require(rects["D8"]).height == 30)
        #expect(try #require(rects["D8t"]).height == 51)
    }

    // MARK: - Lint: an override's finding names only what the override stores

    private static let overrideJSON = """
    {"version": "2.26", "children": [
      {"type": "frame", "id": "Crd01", "name": "Card", "reusable": true, "x": 0, "y": 0, "width": 200, "height": 40,
       "children": [{"type": "text", "id": "Ttl01", "name": "Title", "content": "Title", "height": 50, "fill": "#000000"}]},
      {"type": "ref", "id": "Ins01", "name": "First", "ref": "Crd01", "x": 0, "y": 100,
       "descendants": {"Ttl01": {"width": 120}}},
      {"type": "ref", "id": "Ins02", "name": "Second", "ref": "Crd01", "x": 0, "y": 200,
       "descendants": {"Ttl01": {"textGrowth": "fixed-width", "width": "fit_content"}}}
    ]}
    """

    @Test("An instance's finding names the size its override writes, not the component's own, which the component's row reports")
    func overrideFindingNamesOnlyItsOwnSizes() throws {
        let document = try EditableDocument(from: PenParser.parse(Self.overrideJSON))
        let found = try DocumentLinter.findings(in: document).filter { $0.check == .textSizeIgnored }
        #expect(found.compactMap(\.nodeID).sorted() == ["Ins01/Ttl01", "Ttl01"])
        let instance = try #require(found.first { $0.nodeID == "Ins01/Ttl01" })
        #expect(instance.message.contains("kind.width=120"), "\(instance.message)")
        #expect(!instance.message.contains("height"), "\(instance.message)")
        let write = DocumentLinter.textSizeIgnoredFinding(instance: "Ins01", descendantKey: "Ttl01", in: document)
        #expect(write?.message == instance.message)
        #expect(DocumentLinter.textSizeIgnoredFinding(instance: "Ins02", descendantKey: "Ttl01", in: document) == nil)
    }

    // MARK: - Planner: a fit_content(N) width is a width a fixed growth wraps at

    @Test("Auto to fixed width keeps a written fit_content(N), which Pen wraps at N")
    func fitContentFallbackKept() throws {
        // Pen 0.3.22 lays a fixed-width text with width fit_content(150) out 150 wide.
        let document = EditableDocument(from: frame("Col", width: .fixed(300), height: .fixed(300), layout: .vertical, [
            text("T", "fit content two hundred", width: .fitContent(fallback: 200)),
        ]))
        let plan = try EditPlanner.plan(.set(["kind.textGrowth": .string("fixed-width")]), at: .path(["Col", "T"]), in: document)
        try WrapFixture.apply(plan.operations, to: document)
        let node = try #require(document.node(id: "T"))
        guard case let .text(data) = node.kind else { Issue.record("not a text"); return }
        #expect(data.width == .fitContent(fallback: 200), "\(String(describing: data.width))")
    }
}
