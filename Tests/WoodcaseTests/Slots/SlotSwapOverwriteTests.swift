//
//  SlotSwapOverwriteTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A swap that moves a fill onto a key the instance already stores replaces what was
/// there, and says so (``SwapPlan/divergences``).
struct SlotSwapOverwriteTests {
    private static let components = """
    {"id": "Aaa", "type": "frame", "reusable": true, "width": 90, "height": 35, "layout": "none", "children": [
      {"id": "La", "name": "Main", "type": "frame", "slot": [], "width": 90, "height": 35, "layout": "none"}]},
    {"id": "Bbb", "type": "frame", "reusable": true, "width": 90, "height": 35, "layout": "none", "children": [
      {"id": "Lb", "name": "Main", "type": "frame", "slot": [], "width": 90, "height": 35, "layout": "none"}]},
    {"id": "Box", "type": "frame", "reusable": true, "width": 90, "height": 35, "layout": "none", "children": [
      {"id": "Bh", "type": "frame", "slot": [], "width": 90, "height": 35, "layout": "none"}]}
    """

    private static let fills = """
    {"La": {"children": [{"id": "New", "type": "rectangle", "width": 5, "height": 5}]},
     "Lb": {"opacity": 0.5, "children": [{"id": "Old", "type": "rectangle", "width": 5, "height": 5}]}}
    """

    private func document(_ use: String) throws -> EditableDocument {
        let json = "{\"version\": \"2.21\", \"children\": [\(Self.components), \(use)]}"
        return try EditableDocument(from: PenParser.parse(Data(json.utf8)))
    }

    @Test("A swap that overwrites a stored entry goes through and names the key", arguments: [
        ("Use", #"{"id": "Use", "type": "ref", "ref": "Aaa", "descendants": \#(fills)}"#),
        ("Use/In", #"{"id": "Use", "type": "ref", "ref": "Box", "descendants": {"Bh": {"children": [{"id": "In", "type": "ref", "ref": "Aaa", "descendants": \#(fills)}]}}}"#),
    ])
    func reportsOverwrite(instance: String, use: String) throws {
        let doc = try document(use)

        let plan = try EditPlanner.planSwap(instanceID: instance, to: "Bbb", in: doc)

        #expect(plan.keptSlots == ["Main"])
        #expect(plan.divergences.map(\.kind) == [.overwrittenOverride])
        let divergence = try #require(plan.divergences.first)
        #expect(divergence.target == "Lb")
        #expect(divergence.severity == .divergence)
        #expect(divergence.note.contains("`children`"), "\(divergence.note)")
        #expect(!divergence.note.contains("opacity"), "\(divergence.note)")
        for operation in plan.operations {
            try doc.apply(operation)
        }
        guard case let .ref(data)? = doc.nodes["Use"]?.kind else { Issue.record("not a ref"); return }
        let stored = try String(decoding: JSONEncoder().encode(data.descendants), as: UTF8.self)
        #expect(stored.contains("\"New\""))
        #expect(!stored.contains("\"Old\""))
    }
}
