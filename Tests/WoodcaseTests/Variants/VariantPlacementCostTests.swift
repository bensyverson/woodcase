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
    /// A component sheet: `count` sets, each followed by an instance of its second variant.
    private static func sheet(count: Int) throws -> EditableDocument {
        var children: [String] = []
        for index in 0 ..< count {
            let id = "set\(index)"
            children.append(
                #"{"type":"variants","id":"\#(id)","reusable":{"s":["a","b"]},"gap":10,"children":["#
                    + #"{"type":"rectangle","id":"\#(id)a","reusable":{"s":"a"},"width":40,"height":20},"#
                    + #"{"type":"rectangle","id":"\#(id)b","reusable":{"s":"b"},"width":50,"height":30}]}"#
            )
            children.append(#"{"type":"ref","id":"use\#(index)","ref":"\#(id)","variant":{"s":"b"}}"#)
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
}
