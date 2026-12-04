//
//  VariantDetachCostBench.swift
//  WoodcaseBench
//

import Foundation
import Woodcase

/// What detaching every instance of a variants set costs: a delete of the set under
/// ``EditOperation/DeleteNode/Instances/detach``, for a set of 24 variants of 13 nodes
/// each and 25, 100 and 400 instances that write no position, so each takes its
/// variant's place in the set.
enum VariantDetachCostBench {
    /// The bench.
    static let bench = Bench(
        name: "variant-detach-cost",
        summary: "Deleting a variants set, detaching its unpositioned instances",
        run: { _ in try run() }
    )

    private static func document(instances: Int) throws -> PenDocument {
        let values = (0 ..< 24).map { "v\($0)" }
        let variants = values.map { value in
            let leaves = (0 ..< 12).map { #"{"type":"rectangle","id":"\#(value)l\#($0)","width":6,"height":6}"# }
            return #"{"type":"frame","id":"\#(value)","reusable":{"s":"\#(value)"},"gap":2,"children":[\#(leaves.joined(separator: ","))]}"#
        }
        let axis = values.map { "\"\($0)\"" }.joined(separator: ",")
        let set = #"{"type":"variants","id":"set01","reusable":{"s":[\#(axis)]},"gap":10,"children":[\#(variants.joined(separator: ","))]}"#
        let refs = (0 ..< instances).map { #"{"type":"ref","id":"i\#($0)","ref":"set01","variant":{"s":"v\#($0 % 24)"}}"# }
        let nodes = ([set] + refs).joined(separator: ",")
        return try PenParser.parse(Data(#"{"version":"2.26","children":[\#(nodes)]}"#.utf8))
    }

    private static func run() throws {
        for instances in [25, 100, 400] {
            let source = try document(instances: instances)
            let runs = 7
            var documents = (0 ..< runs).map { _ in EditableDocument(from: source) }
            try BenchClock.measure("delete a set, detaching \(instances) instances", runs: runs) {
                let editable = documents.removeLast()
                try editable.apply(.deleteNode(EditOperation.DeleteNode(nodeID: "set01", instances: .detach)))
            }
        }
    }
}
