//
//  PenRefExpanderSlotKeyTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// How ``PenRefExpander`` applies an override keyed to a node written into a nested
/// instance's slot: only under the one key Pen keeps for it
/// (`project/2026-12-02-slot-override-keys-0.3.22.md`).
struct PenRefExpanderSlotKeyTests {
    /// `Card` places a `Slot` instance and writes a `Chip` rectangle into its hole.
    private static func document(descendants: String) throws -> PenDocument {
        let json = """
        {"version": "2.17", "children": [
          {"id": "Slot", "type": "frame", "reusable": true, "width": 100, "height": 40, "children": [
            {"id": "Hole", "type": "frame", "width": 60, "height": 30, "children": []}]},
          {"id": "Card", "type": "frame", "reusable": true, "width": 100, "height": 40, "children": [
            {"id": "Place", "type": "ref", "ref": "Slot", "descendants": {"Hole": {"children": [
              {"id": "Chip", "type": "rectangle", "width": 20, "height": 20, "fill": "#FF0000"},
              {"id": "Zone", "type": "rectangle", "width": 20, "height": 20, "fill": "#FF0000"}]}}}]},
          {"id": "Inst", "type": "ref", "ref": "Card", "descendants": \(descendants)}
        ]}
        """
        return try PenParser.parse(Data(json.utf8))
    }

    /// The expanded rectangle with this id, anywhere in the document.
    private static func rectangle(_ id: String, in document: PenDocument) -> PenNode.RectangleData? {
        func find(_ nodes: [PenNode]) -> PenNode.RectangleData? {
            for node in nodes {
                if node.id == id, case let .rectangle(data) = node.kind {
                    return data
                }
                if let found = find(node.kind.inlineChildren) {
                    return found
                }
            }
            return nil
        }
        return find(document.pages[0].children)
    }

    private static func fill(_ id: String, in document: PenDocument) -> String? {
        guard case let .shorthand(color)? = rectangle(id, in: document)?.fills?.all.first else { return nil }
        return color
    }

    @Test("A bare key reaches the node the component wrote into a nested slot")
    func bareKeyReachesSlotContent() throws {
        let expanded = try PenRefExpander.expand(Self.document(descendants: ##"{"Chip": {"fill": "#0000FF"}}"##))

        #expect(Self.fill("Inst/Place/Chip", in: expanded) == "#0000FF")
        #expect(Self.fill("Inst/Place/Zone", in: expanded) == "#FF0000")
    }

    @Test("A path to a node with a bare key applies nothing, beside the bare key or alone")
    func otherSpellingAppliesNothing() throws {
        let expanded = try PenRefExpander.expand(Self.document(
            descendants: ##"{"Chip": {"height": 10}, "Place/Chip": {"fill": "#00FF00"}, "Place/Zone": {"height": 10}}"##
        ))

        #expect(Self.fill("Inst/Place/Chip", in: expanded) == "#FF0000")
        #expect(Self.rectangle("Inst/Place/Chip", in: expanded)?.height == .fixed(10))
        #expect(Self.rectangle("Inst/Place/Zone", in: expanded)?.height == .fixed(20))
    }
}
