//
//  PenTextAutoGrowthSizeTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// An `auto` text — `textGrowth` absent or `auto` — is laid out at its content's size, one
/// line per paragraph, whatever `width` and `height` it writes: Pen's schema says the growth
/// is "required before width/height take effect" (Ben's ruling, 2026-12-05). The boards
/// Pen itself laid out are `layout-text-auto-ignores-size` in `PenLayoutEngineTests`.
@MainActor
struct PenTextAutoGrowthSizeTests {
    init() {
        TestFontRegistration.registerTestFonts()
    }

    private func text(
        width: PenSizing? = nil, height: PenSizing? = nil, growth: PenTextGrowth? = nil, content: String = "Fixed width but auto growth"
    ) -> PenNode.TextData {
        PenNode.TextData(
            width: width, height: height, content: .literal(content), textGrowth: growth,
            fontFamily: .literal("IBM Plex Sans"), fontSize: .literal(13)
        )
    }

    // MARK: - The sizes that take effect

    @Test("An auto text's written width and height do not take effect; a fixed-width text's height does not either")
    func laidOutSizes() {
        let auto = text(width: .fixed(60), height: .fixed(50))
        #expect(auto.laidOutWidth == nil)
        #expect(auto.laidOutHeight == nil)
        let explicit = text(width: .fillContainer(fallback: nil), growth: .auto)
        #expect(explicit.laidOutWidth == nil)
        let wide = text(width: .fixed(60), height: .fixed(50), growth: .fixedWidth)
        #expect(wide.laidOutWidth == .fixed(60))
        #expect(wide.laidOutHeight == nil)
        let boxed = text(width: .fixed(60), height: .fixed(50), growth: .fixedWidthHeight)
        #expect(boxed.laidOutWidth == .fixed(60))
        #expect(boxed.laidOutHeight == .fixed(50))
    }

    @Test("The ignored sizes are an auto text's written ones that would size it, not a bare fit_content")
    func ignoredSizes() {
        #expect(text(width: .fixed(60)).ignoredSizes == [.width])
        #expect(text(height: .fixed(50)).ignoredSizes == [.height])
        #expect(text(width: .fillContainer(fallback: nil), height: .fillContainer(fallback: nil)).ignoredSizes == [.width, .height])
        #expect(text(width: .fitContent(fallback: 40)).ignoredSizes == [.width])
        #expect(text(width: .fitContent(fallback: nil), height: .fitContent(fallback: nil)).ignoredSizes.isEmpty)
        #expect(text().ignoredSizes.isEmpty)
        #expect(text(width: .fixed(60), growth: .fixedWidth).ignoredSizes.isEmpty)
        #expect(text(width: .fixed(60), height: .fixed(10), growth: .fixedWidth).ignoredSizes == [.height])
        #expect(text(width: .fixed(60), height: .fitContent(fallback: nil), growth: .fixedWidth).ignoredSizes.isEmpty)
        #expect(text(width: .fixed(60), height: .fixed(50), growth: .fixedWidthHeight).ignoredSizes.isEmpty)
    }

    @Test("The layout's sizing of an auto text is fit_content on both axes, whatever it writes")
    func layoutSizing() {
        let node = PenNode(id: "T", common: PenNodeCommon(), kind: .text(text(width: .fixed(60), height: .fillContainer(fallback: nil))))
        #expect(PenLayoutEngine.widthSizing(of: node) == .fitContent(fallback: nil))
        #expect(PenLayoutEngine.heightSizing(of: node) == .fitContent(fallback: nil))
        let wide = PenNode(id: "W", common: PenNodeCommon(), kind: .text(text(width: .fixed(60), height: .fixed(10), growth: .fixedWidth)))
        #expect(PenLayoutEngine.widthSizing(of: wide) == .fixed(60))
        #expect(PenLayoutEngine.heightSizing(of: wide) == .fitContent(fallback: nil))
    }

    // MARK: - Layout

    /// A 400 × 200 column holding `children`.
    private func column(_ children: [PenNode]) -> PenDocument {
        PenDocument(version: "2.26", children: [
            PenNode(id: "Col", common: PenNodeCommon(), kind: .frame(PenNode.FrameData(
                width: .fixed(400), height: .fixed(200), layout: .vertical, children: children
            ))),
        ])
    }

    @Test("An auto text with a fixed width and height is laid out at its content's size, on one line")
    func fixedSizeIgnored() throws {
        let free = PenLayoutEngine.layout(column([PenNode(id: "Free", common: PenNodeCommon(), kind: .text(text()))]))
        let sized = PenLayoutEngine.layout(column([PenNode(id: "Sized", common: PenNodeCommon(), kind: .text(text(width: .fixed(60), height: .fixed(50))))]))
        let want = try #require(free["Free"])
        let got = try #require(sized["Sized"])
        #expect(got.width == want.width && got.height == want.height)
        #expect(got.width > 60)
        // The same width with fixed-width growth wraps at it.
        let wrapped = PenLayoutEngine.layout(column([PenNode(id: "Wide", common: PenNodeCommon(), kind: .text(text(width: .fixed(60), growth: .fixedWidth)))]))
        let wide = try #require(wrapped["Wide"])
        #expect(wide.width == 60 && wide.height > want.height)
    }

    @Test("A fill_container auto text is not stretched to its column, nor held to it")
    func fillIgnored() throws {
        let long = "A short line that would wrap if it were held to the frame's width, which it is not at all"
        let rects = PenLayoutEngine.layout(column([
            PenNode(id: "Fill", common: PenNodeCommon(), kind: .text(text(width: .fillContainer(fallback: nil), content: long))),
            PenNode(id: "Short", common: PenNodeCommon(), kind: .text(text(width: .fillContainer(fallback: nil), content: "Short"))),
        ]))
        let fill = try #require(rects["Fill"])
        #expect(fill.width > 400)
        #expect(fill.height < 20)
        #expect(try #require(rects["Short"]).width < 100)
    }

    @Test("A fixed-width text with a written height wraps at its width and grows to its lines")
    func fixedWidthHeightIgnored() throws {
        let free = PenLayoutEngine.layout(column([PenNode(id: "Free", common: PenNodeCommon(), kind: .text(text(width: .fixed(60), growth: .fixedWidth)))]))
        let held = PenLayoutEngine.layout(column([PenNode(id: "Held", common: PenNodeCommon(), kind: .text(text(width: .fixed(60), height: .fixed(10), growth: .fixedWidth)))]))
        let want = try #require(free["Free"])
        let got = try #require(held["Held"])
        #expect(got.width == 60 && got.height == want.height)
        #expect(got.height > 10)
    }
}
