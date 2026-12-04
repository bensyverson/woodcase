//
//  VariantStaticExpandFontsTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// ``PenRefExpander/expand(_:for:imported:theme:)`` measures a variants set's text in the
/// document's own declared fonts (leaf `qtYfuo`).
///
/// Core Text registration is process-global and irreversible, so "Woodcase Expanded Mono",
/// a renamed copy of JetBrains Mono (`scripts/rename-font-family`), is owned by this one
/// test and used by no other.
@Suite("Static expansion fonts")
struct VariantStaticExpandFontsTests {
    @Test("expand(document) registers the document's local declared fonts before it measures a set")
    func registersDeclaredFonts() throws {
        let family = "Woodcase Expanded Mono"
        let font = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fonts/WoodcaseExpandedMono.ttf")
        let json = #"""
        {"version":"2.26","fonts":[{"name":"\#(family)","url":"\#(font.path)"}],"children":[
         {"type":"variants","id":"set01","reusable":{"s":["a","b"]},"gap":0,"children":[
          {"type":"text","id":"va","reusable":{"s":"a"},"content":"iiiiiiiiii","fontFamily":"\#(family)","fontSize":20},
          {"type":"text","id":"vb","reusable":{"s":"b"},"content":"ii","fontFamily":"\#(family)","fontSize":20}]},
         {"type":"ref","id":"inst1","ref":"set01","variant":{"s":"b"}}]}
        """#
        #expect(!PenTextMeasurer.fontFamilyAvailable(family), "\(family) is already registered in this process")
        let document = try PenParser.parse(Data(json.utf8))
        let expanded = PenRefExpander.expand(document, for: .canvas)
        #expect(PenTextMeasurer.fontFamilyAvailable(family))
        // Ten i's in a monospace face are ten advances wide, far past the fallback's.
        let x = PenLayoutEngine.node(id: "inst1/vb", in: expanded.allPageChildren)?.common.x?.literalValue
        #expect((x ?? 0) > 100, "the instance sits past the first variant, measured in the declared face: \(x ?? -1)")
    }
}
