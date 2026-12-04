//
//  VariantCarriedSlotOverrideTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A copy written into an instance's slot carries the variant values the file already
/// holds, as a copy inserted beside a root does; a value newly typed is still refused.
@MainActor
struct VariantCarriedSlotOverrideTests {
    private static let nodes = #"""
    {"type":"variants","id":"set01","name":"Chip","reusable":{"s":["a","b"]},"children":[
     {"type":"rectangle","id":"va","name":"A","reusable":{"s":"a"},"width":40,"height":20},
     {"type":"rectangle","id":"vb","name":"B","reusable":{"s":"b"},"width":50,"height":30}]},
    {"type":"frame","id":"host","name":"Host","reusable":true,"width":90,"height":90,"children":[
     {"type":"frame","id":"slot1","name":"Slot","slot":[],"width":90,"height":90}]},
    {"type":"ref","id":"hosti","name":"Hosted","ref":"host","descendants":{"slot1":{"children":[
     {"type":"ref","id":"sold","name":"Old","ref":"set01","variant":{"s":"gone"}}]}}},
    {"type":"ref","id":"hostj","name":"Other","ref":"host"}
    """#

    private static func editable() throws -> EditableDocument {
        try VariantFixture.editable(nodes)
    }

    private static func override(
        _ origin: EditOperation.InsertNode.Origin, variant: String, into ref: String = "hostj"
    ) throws -> EditOperation {
        let content = try JSONDecoder().decode(
            AnyCodable.self,
            from: Data(#"[{"type":"ref","id":"snew","ref":"set01","variant":{"s":"\#(variant)"}}]"#.utf8)
        )
        return .overrideDescendant(EditOperation.OverrideDescendant(
            refNodeID: ref, descendantID: "slot1", properties: ["children": content], origin: origin
        ))
    }

    @Test("Duplicating slot content that asks a stale value is carried, not refused")
    func duplicate() throws {
        let document = try Self.editable()
        let plan = try EditPlanner.planDuplicate(nodeIDs: ["hosti/sold"], in: document)
        for operation in plan.operations {
            try document.apply(operation)
        }
        guard case let .ref(data)? = document.nodes["hosti"]?.kind else { throw EditingError.nodeNotFound(id: "hosti") }
        #expect(data.descendants?["slot1"]?.properties["children"] != nil)
        #expect(plan.operations.contains { operation in
            guard case let .overrideDescendant(override) = operation else { return false }
            return override.origin == .carried
        })
    }

    @Test("A carried slot write passes a value the file already holds")
    func carriedHeld() throws {
        let document = try Self.editable()
        try document.apply(Self.override(.carried, variant: "gone"))
    }

    @Test("A carried slot write refuses a value no ref of the file holds")
    func carriedNew() throws {
        let document = try Self.editable()
        #expect(throws: EditingError.self) { try document.apply(Self.override(.carried, variant: "other")) }
    }

    @Test("An authored slot write refuses a stale value the file holds")
    func authoredHeld() throws {
        let document = try Self.editable()
        #expect(throws: EditingError.self) { try document.apply(Self.override(.authored, variant: "gone")) }
    }

    @Test("An override is authored unless it says it is carried")
    func defaultOrigin() {
        #expect(EditOperation.OverrideDescendant(refNodeID: "a", descendantID: "b", properties: [:]).origin == .authored)
    }

    @Test("The origin round-trips through Codable, and an override without one does not decode")
    func codable() throws {
        let operation = try Self.override(.carried, variant: "gone")
        let data = try JSONEncoder().encode(operation)
        #expect(try JSONDecoder().decode(EditOperation.self, from: data) == operation)

        var json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var wrapper = try #require(json["overrideDescendant"] as? [String: Any])
        var inner = try #require(wrapper["_0"] as? [String: Any])
        inner["origin"] = nil
        wrapper["_0"] = inner
        json["overrideDescendant"] = wrapper
        let stripped = try JSONSerialization.data(withJSONObject: json)
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(EditOperation.self, from: stripped) }
    }
}
