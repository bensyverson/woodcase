//
//  VariantSetIDRepairTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Repeated ids across a variants set, which the repair and the reference scans must read
/// as the file's own nodes.
struct VariantSetIDRepairTests {
    private func parse(_ children: String) throws -> PenDocument {
        try PenParser.parse(#"{"version": "2.26", "children": [\#(children)]}"#)
    }

    private func ids(_ document: PenDocument) -> [String] {
        var found: [String] = []
        var pending = Array(document.allPageChildren.reversed())
        while let node = pending.popLast() {
            found.append(node.id)
            pending += node.kind.inlineChildren.reversed()
        }
        return found
    }

    @Test("a repeated id inside a variants set is renamed, the component keeping it")
    func repairReadsSets() throws {
        let document = try parse(#"""
        {"type":"variants","id":"set01","reusable":{"size":["small"]},"children":[
          {"type":"frame","id":"vSmal","reusable":{"size":"small"},"children":[{"type":"frame","id":"Dot01"}]}]},
        {"type":"frame","id":"Dot01","reusable":true},
        {"type":"ref","id":"use01","ref":"Dot01"}
        """#)
        let found = ids(document)
        #expect(Set(found).count == found.count, "\(found)")
        #expect(found.contains("Dot01-2"), "\(found)")
    }

    @Test("two variants of different sets repeating an id are told apart")
    func twoSets() throws {
        let document = try parse(#"""
        {"type":"variants","id":"setA1","reusable":{"size":["small"]},"children":[
          {"type":"frame","id":"vSmal","reusable":{"size":"small"}}]},
        {"type":"variants","id":"setB1","reusable":{"size":["small"]},"children":[
          {"type":"frame","id":"vSmal","reusable":{"size":"small"}}]}
        """#)
        let found = ids(document)
        #expect(Set(found).count == found.count, "\(found)")
    }
}
