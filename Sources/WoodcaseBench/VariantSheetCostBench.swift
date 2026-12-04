//
//  VariantSheetCostBench.swift
//  WoodcaseBench
//

import Foundation
import Woodcase

/// What expanding a component sheet costs: one board holding 10, 20 and 40 variants sets,
/// each followed by an instance of one of its variants, so every set is placed in the
/// context of the board it sits in.
enum VariantSheetCostBench {
    /// The bench.
    static let bench = Bench(
        name: "variant-sheet-cost",
        summary: "Expanding a board of variants sets and their instances",
        run: { _ in try run() }
    )

    private static func document(sets: Int) throws -> PenDocument {
        var children: [String] = []
        for index in 0 ..< sets {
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
        return try PenParser.parse(Data(#"{"version":"2.26","children":[\#(board)]}"#.utf8))
    }

    private static func run() throws {
        for sets in [10, 20, 40] {
            let source = try document(sets: sets)
            let runs = 7
            var documents = (0 ..< runs).map { _ in EditableDocument(from: source) }
            BenchClock.measure("expand a board of \(sets) sets and their uses", runs: runs) {
                _ = documents.removeLast().expandedDocument()
            }
        }
    }
}
