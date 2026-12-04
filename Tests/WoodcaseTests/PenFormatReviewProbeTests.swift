//
//  PenFormatReviewProbeTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Open findings from the format review of the move to 2.26, each a failing probe until
/// it is fixed. Pen's side was probed with pen CLI 0.3.22, headless (2026-12-02).
struct PenFormatReviewProbeTests {
    private func parse(_ children: String, version: String = "2.26") throws -> PenDocument {
        try PenParser.parse(#"{"version": "\#(version)", "children": [\#(children)]}"#)
    }

    private func json(_ string: String) throws -> AnyCodable {
        try JSONDecoder().decode(AnyCodable.self, from: Data(string.utf8))
    }

    @Test("Renaming a repeated id keeps the overrides that reached the renamed node", .disabled("Issue 5ykOLv"))
    func renamedOverrideTarget() throws {
        let document = try parse(#"""
        {"type":"frame","id":"CmpA1","reusable":true,"children":[{"type":"text","id":"Lbl01","content":"A"}]},
        {"type":"frame","id":"CmpB1","reusable":true,"children":[{"type":"text","id":"Lbl01","content":"B"}]},
        {"type":"ref","id":"RefB1","ref":"CmpB1","descendants":{"Lbl01":{"content":"OVERRIDDEN"}}}
        """#)
        let expanded = PenRefExpander.expand(document)
        let text = try PenParser.encodeToString(expanded)
        #expect(text.contains("OVERRIDDEN"), "\(text)")
    }

    private static let withSet = #"""
    {"type":"frame","id":"Dot01","reusable":true,"width":10,"height":10},
    {"type":"variants","id":"set01","reusable":{"size":["small"]},"children":[
      {"type":"frame","id":"vSmal","reusable":{"size":"small"},"children":[{"type":"ref","id":"inVar","ref":"Dot01"}]}]}
    """#

    @Test("An id a variants set holds is taken")
    func variantChildIDTaken() throws {
        let document = try EditableDocument(from: parse(Self.withSet))
        let node = PenNode(id: "vSmal", common: PenNodeCommon(), kind: .rectangle(.init()))
        #expect(throws: EditingError.duplicateNodeID(id: "vSmal")) {
            try document.apply(.insertNode(.init(node: node, pageID: nil)))
        }
    }

    @Test("Deleting a component a variants set instances is refused")
    func variantRefStranded() throws {
        let document = try EditableDocument(from: parse(Self.withSet))
        #expect(throws: EditingError.componentHasInstances(componentID: "Dot01", instanceIDs: ["inVar"])) {
            try document.apply(.deleteNode(.init(nodeID: "Dot01")))
        }
    }
}
