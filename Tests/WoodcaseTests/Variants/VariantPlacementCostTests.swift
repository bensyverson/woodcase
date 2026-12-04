//
//  VariantPlacementCostTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A board holding many variants sets and their uses is placed from one layout of the
/// board, not one per set (job cbTcwB).
@MainActor
struct VariantPlacementCostTests {
    /// A component sheet: `count` sets, each followed by an instance of its second variant,
    /// drawn straight in the board, or with `groupedUses` inside a group holding a rectangle.
    private static func sheet(count: Int, groupedUses: Bool = false) throws -> EditableDocument {
        var children: [String] = []
        for index in 0 ..< count {
            let id = "set\(index)"
            children.append(
                #"{"type":"variants","id":"\#(id)","reusable":{"s":["a","b"]},"gap":10,"children":["#
                    + #"{"type":"rectangle","id":"\#(id)a","reusable":{"s":"a"},"width":40,"height":20},"#
                    + #"{"type":"rectangle","id":"\#(id)b","reusable":{"s":"b"},"width":50,"height":30}]}"#
            )
            let use = #"{"type":"ref","id":"use\#(index)","ref":"\#(id)","variant":{"s":"b"}}"#
            children.append(
                groupedUses
                    ? #"{"type":"group","id":"group\#(index)","children":["#
                    + #"{"type":"rectangle","id":"rect\#(index)","x":0,"y":0,"width":10,"height":10},"# + use + "]}"
                    : use
            )
        }
        let board = #"{"type":"frame","id":"board","width":600,"height":2000,"layout":"vertical","gap":8,"children":["#
            + children.joined(separator: ",") + "]}"
        let json = #"{"version":"2.26","children":[{"type":"page","id":"page","name":"Page 1","children":[\#(board)]}]}"#
        return try EditableDocument(from: PenParser.parse(Data(json.utf8)))
    }

    @Test("One placement lays a board out once for all of its sets", arguments: [5, 40])
    func oneLayoutPerBoard(count: Int) throws {
        let editable = try Self.sheet(count: count)
        let placement = editable.variantPlacement()
        _ = try PenRefExpander.expand(
            editable.materializeSubtree(rootID: "board"),
            registry: editable.materializedComponents(),
            loops: editable.componentLoopIndex,
            placement: placement
        )
        #expect(placement.layoutCount == 1)
    }

    /// Uses inside groups can size the board, so it is laid out again with the anchors found;
    /// they settle after one more layout here, however many sets the sheet holds.
    @Test("A sheet whose uses sit in groups settles in two layouts", arguments: [5, 40])
    func groupedUsesSettleInTwoLayouts(count: Int) throws {
        let editable = try Self.sheet(count: count, groupedUses: true)
        let placement = editable.variantPlacement()
        _ = try PenRefExpander.expand(
            editable.materializeSubtree(rootID: "board"),
            registry: editable.materializedComponents(),
            loops: editable.componentLoopIndex,
            placement: placement
        )
        #expect(placement.layoutCount == 2)
    }
}
