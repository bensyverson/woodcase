//
//  VariantGroupPlacementTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A variants set is measured in the layout of its board, which also draws uses of the
/// board's other sets; a use inside a group sizes the group, so it feeds back into the
/// set's own layout (job cbTcwB).
@MainActor
struct VariantGroupPlacementTests {
    private static func editable(_ nodes: String) throws -> EditableDocument {
        let json = #"{"version":"2.26","children":[{"type":"page","id":"page","name":"Page 1","children":[\#(nodes)]}]}"#
        return try EditableDocument(from: PenParser.parse(Data(json.utf8)))
    }

    private static func set(_ id: String, extra: String) -> String {
        #"{"type":"variants","id":"\#(id)","reusable":{"s":["a","b"]},"gap":10,\#(extra)"children":["#
            + #"{"type":"rectangle","id":"\#(id)a","reusable":{"s":"a"},"width":40,"height":20},"#
            + #"{"type":"rectangle","id":"\#(id)b","reusable":{"s":"b"},"width":50,"height":30}]}"#
    }

    private static func group(_ id: String, using set: String) -> String {
        #"{"type":"group","id":"\#(id)","children":[{"type":"rectangle","id":"\#(id)r","x":0,"y":0,"width":10,"height":10},"#
            + #"{"type":"ref","id":"\#(id)use","ref":"\#(set)","variant":{"s":"b"}}]}"#
    }

    private static let fill = #""layout":"vertical","height":"fill_container","justifyContent":"end","#

    private func y(_ editable: EditableDocument, _ id: String) throws -> Double? {
        try editable.expandRef(nodeID: id).expandedNode.common.y?.literalValue
    }

    /// A (fill height, packed to the end) shares a fixed-height board with a group holding a
    /// rectangle and a use of set B's second variant. B stacks vertically, so the use is
    /// placed at y = 30 and the group is 60 tall: A is 350 tall and its second variant sits
    /// at y = 320, as the board draws it.
    @Test("A set's anchors see a sibling set's placed use inside a group that sizes the board", arguments: ["useA", "Guse"])
    func siblingUseInGroup(askFirst: String) throws {
        let editable = try Self.editable(Self.siblingBoard)
        if askFirst != "useA" {
            _ = try y(editable, askFirst)
        }
        #expect(try y(editable, "useA") == 320)
    }

    /// One level of dependency takes three layouts: the unplaced one, one with the
    /// anchors it found, and one that finds them unchanged.
    @Test("One level of dependency settles in three layouts")
    func siblingLayoutCount() throws {
        let editable = try Self.editable(Self.siblingBoard)
        let placement = editable.variantPlacement()
        _ = try PenRefExpander.expand(
            editable.materializeSubtree(rootID: "board"),
            registry: editable.materializedComponents(),
            loops: editable.componentLoopIndex,
            placement: placement
        )
        #expect(placement.layoutCount == 3)
    }

    private static let siblingBoard: String = #"{"type":"frame","id":"board","layout":"vertical","width":300,"height":500,"children":["#
        + Self.set("A", extra: Self.fill) + "," + Self.set("B", extra: #""layout":"vertical","#) + ","
        + #"{"type":"group","id":"G","children":[{"type":"rectangle","id":"r","x":0,"y":0,"width":10,"height":10},"#
        + #"{"type":"ref","id":"Guse","ref":"B","variant":{"s":"b"}}]},"#
        + #"{"type":"ref","id":"useA","ref":"A","variant":{"s":"b"}}]}"#

    /// Three columns: C's use inside a group sizes B's column, B's use inside a group sizes
    /// A's column. C's variant sits at 30; B is then 440 tall, so its variant sits at 410
    /// and A's group is 440 tall; A is 60 tall and its variant sits at 30. The first
    /// layout, with every use unplaced, says 440 for A, the second 0: it takes one pass
    /// per link of the chain to settle.
    @Test("A chain of uses inside groups settles to the full layout", arguments: ["useA", "useB", "useC"])
    func chain(askFirst: String) throws {
        func column(_ id: String, _ children: [String]) -> String {
            #"{"type":"frame","id":"\#(id)","layout":"vertical","width":100,"height":500,"children":["#
                + children.joined(separator: ",") + "]}"
        }
        let board = #"{"type":"frame","id":"board","layout":"horizontal","width":400,"height":500,"children":["#
            + column("col1", [Self.set("A", extra: Self.fill), Self.group("G1", using: "B")]) + ","
            + column("col2", [Self.set("B", extra: Self.fill), Self.group("G2", using: "C")]) + ","
            + column("col3", [
                Self.set("C", extra: #""layout":"vertical","#),
                #"{"type":"ref","id":"useC","ref":"C","variant":{"s":"b"}}"#,
                #"{"type":"ref","id":"useB","ref":"B","variant":{"s":"b"}}"#,
                #"{"type":"ref","id":"useA","ref":"A","variant":{"s":"b"}}"#,
            ]) + "]}"
        let editable = try Self.editable(board)
        _ = try y(editable, askFirst)
        #expect(try y(editable, "useC") == 30)
        #expect(try y(editable, "useB") == 410)
        #expect(try y(editable, "useA") == 30)
    }
}
