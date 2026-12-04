//
//  ShotThemeTests.swift
//  WoodcaseCommandTests
//

import Foundation
import Testing
import Woodcase
@testable import WoodcaseCommandCore

/// `shot --theme` draws a variants set's instances where Pen places them under that
/// theme, not under the default (leaf `qtYfuo`).
@Suite("shot under a theme")
struct ShotThemeTests {
    /// A set whose gap is `$gap` (10 under `tight`, 30 under `loose`): the second variant's
    /// instance lands 40 + gap along.
    private static let json = #"""
    {"version":"2.26","themes":{"m":["tight","loose"]},"variables":{"gap":{"type":"number","value":[
     {"value":10,"theme":{"m":"tight"}},{"value":30,"theme":{"m":"loose"}}]}},
     "children":[{"type":"page","id":"page","name":"Page 1","children":[
     {"type":"variants","id":"set01","reusable":{"s":["a","b"]},"gap":"$gap","children":[
      {"type":"rectangle","id":"va","reusable":{"s":"a"},"width":40,"height":20},
      {"type":"rectangle","id":"vb","reusable":{"s":"b"},"width":50,"height":30}]},
     {"type":"ref","id":"inst1","ref":"set01","variant":{"s":"b"}}]}]}
    """#

    private static func x(in selection: ShotTargets.Selection) -> Double? {
        PenLayoutEngine.node(id: "inst1/vb", in: selection.document.allPageChildren)?.common.x?.literalValue
    }

    @Test("The selection's document is expanded under the pinned theme")
    @MainActor
    func selectionExpandsUnderTheme() throws {
        let editable = try EditableDocument(from: PenParser.parse(Data(Self.json.utf8)))
        let url = URL(fileURLWithPath: "/tmp/shot-theme.pen")
        let plain = try ShotTargets.select(node: "inst1", outlining: [], in: editable, editing: url)
        let loose = try ShotTargets.select(
            node: "inst1", outlining: [], in: editable, theme: ["m": "loose"], editing: url
        )
        #expect(Self.x(in: plain) == 50)
        #expect(Self.x(in: loose) == 70)
    }
}
