//
//  NestedFillReadTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Reading instances nested in slot fills walks each instance chain's injected nodes
/// once between edits, so a read's cost grows with the chains it names and not
/// exponentially with their depth.
struct NestedFillReadTests {
    private static let depth = 5

    /// Distinct components, each instance filling its component's slot with an instance
    /// of the next.
    private func document() throws -> EditableDocument {
        let components = (0 ... Self.depth).map { level in
            """
            {"id": "C\(level)", "type": "frame", "reusable": true, "children": [
              {"id": "H\(level)", "type": "frame", "slot": []}]}
            """
        }
        var instance = #"{"id": "R\#(Self.depth)", "type": "ref", "ref": "C\#(Self.depth)"}"#
        for level in stride(from: Self.depth - 1, through: 0, by: -1) {
            instance = """
            {"id": "R\(level)", "type": "ref", "ref": "C\(level)", "descendants":
              {"H\(level)": {"children": [\(instance)]}}}
            """
        }
        let json = "{\"version\": \"2.21\", \"children\": [\((components + [instance]).joined(separator: ","))]}"
        return try EditableDocument(from: PenParser.parse(Data(json.utf8)))
    }

    @Test("Each chain's injected nodes are walked once, and again only after an edit")
    func walksEachChainOnce() throws {
        let doc = try document()

        let rows = try TreeView.rows(of: doc, expandInstances: true)

        let first = doc._overrideKeys.injectedWalks
        // One walk per chain, the chains being the instance and each one nested below it.
        #expect(first <= Self.depth + 1, "\(first) walks")
        #expect(try TreeView.rows(of: doc, expandInstances: true) == rows)
        #expect(doc._overrideKeys.injectedWalks == first)

        // An edit reaching the innermost fill is read at once.
        guard case var .ref(data)? = doc.nodes["R0"]?.kind else { Issue.record("not a ref"); return }
        let shallow: AnyCodable = .dictionary(["id": .string("R1"), "type": .string("ref"), "ref": .string("C1")])
        data.descendants = ["H0": PenDescendantOverride(properties: ["children": .array([shallow])])]
        try doc.apply(.updateKind(.init(nodeID: "R0", kind: .ref(data))))

        #expect(try TreeView.rows(of: doc, expandInstances: true).count < rows.count)
        #expect(doc._overrideKeys.injectedWalks > first)
    }
}
