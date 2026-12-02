//
//  NestedFillReadBench.swift
//  WoodcaseBench
//

import Foundation
import Woodcase

/// What an expanded tree read costs as instances nest inside slot fills: distinct
/// components, each instance filling the one slot of its component with an instance of
/// the next, read with ``TreeView`` at each depth.
///
/// Each line also names a checksum of the rows, so two builds can be shown to read the
/// same thing.
enum NestedFillReadBench {
    /// The depth measured when none is given.
    private static let defaultDepth = 5

    /// The bench.
    static let bench = Bench(
        name: "nested-fill-read",
        summary: "Expanded tree reads of instances nested in slot fills, depth by depth",
        arguments: "[max-depth]",
        run: { arguments in try run(arguments) }
    )

    /// One page instance with `depth` instances nested in fills below it.
    private static func document(depth: Int) throws -> EditableDocument {
        let components = (0 ... depth).map { level in
            """
            {"id": "C\(level)", "type": "frame", "reusable": true, "children": [
              {"id": "H\(level)", "type": "frame", "slot": []}]}
            """
        }
        var instance = #"{"id": "R\#(depth)", "type": "ref", "ref": "C\#(depth)"}"#
        for level in stride(from: depth - 1, through: 0, by: -1) {
            instance = """
            {"id": "R\(level)", "type": "ref", "ref": "C\(level)", "descendants":
              {"H\(level)": {"children": [\(instance)]}}}
            """
        }
        let json = "{\"version\": \"2.21\", \"children\": [\((components + [instance]).joined(separator: ","))]}"
        return try EditableDocument(from: PenParser.parse(Data(json.utf8)))
    }

    /// A stable checksum of the rows' encoding (FNV-1a).
    private static func checksum(_ rows: [TreeRow]) throws -> UInt64 {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try encoder.encode(rows).reduce(0xCBF2_9CE4_8422_2325) { ($0 ^ UInt64($1)) &* 0x100_0000_01B3 }
    }

    /// Reads each depth up to the one asked for.
    private static func run(_ arguments: [String]) throws {
        guard let depth = arguments.first.map({ Int($0) }) ?? defaultDepth, depth >= 1 else {
            throw Bench.UsageError(description: "usage: WoodcaseBench nested-fill-read [max-depth]")
        }
        for level in 1 ... depth {
            let document = try document(depth: level)
            var rows: [TreeRow] = []
            try BenchClock.measure("nested-fill-read depth \(level)", runs: 3) {
                rows = try TreeView.rows(of: document, expandInstances: true)
            }
            try print("PROBE nested-fill-read depth \(level) rows \(rows.count) checksum \(checksum(rows))")
        }
    }
}
