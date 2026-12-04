//
//  VariantOverrideReviewProbeTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Review probes for the override-variant guard (commits 3862580 and 6d0b0ec).
@MainActor
struct VariantOverrideReviewProbeTests {
    private static let set = #"""
    {"type":"variants","id":"set01","name":"Btn","reusable":{"size":["small","large"]},"children":[
      {"type":"frame","id":"vSmal","name":"S","reusable":{"size":"small"},"width":10,"height":10},
      {"type":"frame","id":"vLarg","name":"L","reusable":{"size":"large"},"width":20,"height":20}]},
    {"type":"frame","id":"Card1","name":"Card","reusable":true,"children":[
      {"type":"ref","id":"Btn01","name":"Button","ref":"set01"},
      {"type":"ref","id":"Btn02","name":"Button2","ref":"set01"},
      {"type":"frame","id":"Body1","name":"Body","slot":["ref"],"width":50,"height":50}]}
    """#

    private func document(_ extra: String) throws -> EditableDocument {
        try EditableDocument(from: PenParser.parse(#"{"version":"2.26","children":[\#(Self.set),\#(extra)]}"#))
    }

    private func json(_ text: String) throws -> AnyCodable {
        try JSONDecoder().decode(AnyCodable.self, from: Data(text.utf8))
    }

    @Test("a stale value held on one nested instance does not license the same value on another", .disabled("to file: F2 override exemption keys on (target, variant), not on the nested instance"))
    func exemptionIsPerTarget() throws {
        let document = try document(#"{"type":"ref","id":"Inst1","name":"I","ref":"Card1","descendants":{"Btn01":{"variant":{"size":"gone"}}}}"#)
        let operation = try EditOperation.overrideDescendant(.init(
            refNodeID: "Inst1", descendantID: "Btn02", properties: ["variant": json(#"{"size":"gone"}"#)]
        ))
        #expect(throws: EditingError.self) { try document.apply(operation) }
    }

    @Test("a paste into a slot of a ref the file already holds with a stale variant is carried, not refused", .disabled("to file: F3 paste/duplicate into a slot is an authored override and refuses a stale value the file holds"))
    func pasteStaleRefIntoSlot() throws {
        let document = try document(#"""
        {"type":"ref","id":"Inst1","name":"I","ref":"Card1"},
        {"type":"frame","id":"Loose","name":"Loose","x":300,"y":0,"width":40,"height":40,"children":[
          {"type":"ref","id":"Held1","name":"H","ref":"set01","variant":{"size":"gone"}}]}
        """#)
        let clip = try PenClip.extract(nodeIDs: ["Loose"], from: document)
        let plan = try clip.plan(into: document, at: .inside(containerID: "Inst1/Body1"))
        try PasteFixture.apply(plan, to: document)
    }

    @Test("a paste beside a root, of a ref the file holds with a stale variant, is carried")
    func pasteStaleRefOnCanvas() throws {
        let document = try document(#"""
        {"type":"ref","id":"Held1","name":"H","ref":"set01","variant":{"size":"gone"},"x":300,"y":0}
        """#)
        let clip = try PenClip.extract(nodeIDs: ["Held1"], from: document)
        let plan = try clip.plan(into: document, at: .inPlace)
        try PasteFixture.apply(plan, to: document)
    }

    @Test("an insert carrying both a component and an instance whose override asks a bad value is refused")
    func componentAndInstanceTogether() throws {
        let document = try document(#"{"type":"frame","id":"Pad01","name":"Pad","width":5,"height":5}"#)
        let node = try PenParser.parse(#"""
        {"version":"2.26","children":[{"type":"frame","id":"Wrap1","name":"Wrap","width":100,"height":100,"children":[
          {"type":"frame","id":"Card2","name":"Card2","reusable":true,"children":[
            {"type":"ref","id":"Btn21","name":"B","ref":"set01"}]},
          {"type":"ref","id":"Inst2","name":"I","ref":"Card2","descendants":{"Btn21":{"variant":{"size":"gone"}}}}]}]}
        """#).allPageChildren[0]
        #expect(throws: EditingError.self) {
            try document.apply(.insertNode(.init(node: node, pageID: nil)))
        }
    }
}
