//
//  DroppedKeyPreservationTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// An entry stored under a spelling Pen drops draws nothing, so a detach or a slot write
/// neither rewrites nor removes it, and succeeds beside it.
@MainActor
struct DroppedKeyPreservationTests {
    private static let components = """
    {"id": "Kay", "name": "Kay", "type": "frame", "reusable": true, "width": 20, "height": 20, "layout": "none", "children": [
      {"id": "Kk", "type": "rectangle", "width": 5, "height": 5}]},
    {"id": "Slot2", "type": "frame", "reusable": true, "width": 80, "height": 30, "layout": "none", "children": [
      {"id": "Hole2", "name": "Hole2", "type": "frame", "slot": [], "width": 80, "height": 30, "layout": "none"}]},
    {"id": "Slot1", "type": "frame", "reusable": true, "width": 90, "height": 35, "layout": "none", "children": [
      {"id": "Hole1", "name": "Hole1", "type": "frame", "slot": [], "width": 90, "height": 35, "layout": "none"}]},
    {"id": "Scr01", "type": "frame", "reusable": true, "width": 100, "height": 40, "layout": "none", "children": [
      {"id": "Ins0A", "name": "Ins0A", "type": "ref", "ref": "Slot1", "descendants": {"Hole1": {"children": [
        {"id": "InsB", "name": "InsB", "type": "ref", "ref": "Slot2"}]}}}]},
    {"id": "Leaf", "type": "frame", "reusable": true, "width": 100, "height": 40, "layout": "none", "children": [
      {"id": "Hole", "name": "Hole", "type": "frame", "slot": [], "width": 90, "height": 35, "layout": "none", "children": [
        {"id": "Fr", "name": "Fr", "type": "frame", "width": 40, "height": 30, "layout": "none", "children": [
          {"id": "Gg", "name": "Gg", "type": "rectangle", "width": 5, "height": 5}]}]}]},
    {"id": "Wrap", "type": "frame", "reusable": true, "width": 100, "height": 40, "layout": "none", "children": [
      {"id": "In", "name": "In", "type": "ref", "ref": "Leaf"}]}
    """

    private func document(_ uses: String) throws -> EditableDocument {
        let json = "{\"version\": \"2.21\", \"children\": [\(Self.components), \(uses)]}"
        return try EditableDocument(from: PenParser.parse(Data(json.utf8)))
    }

    private func stored(_ id: String, in doc: EditableDocument) -> [String: PenDescendantOverride] {
        guard case let .ref(data) = doc.nodes[id]?.kind else { return [:] }
        return data.descendants ?? [:]
    }

    private func remove(_ id: String, detach: Bool, in doc: EditableDocument) throws {
        _ = try BatchApplier.applyOne(
            .rm(BatchOperation.RemoveOp(target: #require(NodeAddress(id)), components: detach ? .detach : .refuse)), to: doc
        )
    }

    private static let oldFill = """
    {"id": "Use", "name": "Use", "type": "ref", "ref": "Scr01", "descendants":
      {"Ins0A/InsB/Hole2": {"children": [{"id": "Kin", "type": "ref", "ref": "Kay"}]}}}
    """

    @Test("A detaching delete leaves an old-spelled fill as written")
    func removeDetachBesideDroppedFill() throws {
        let doc = try document(Self.oldFill)
        let before = stored("Use", in: doc)

        try remove("Kay", detach: true, in: doc)

        #expect(doc.nodes["Kay"] == nil)
        #expect(stored("Use", in: doc) == before)
    }

    @Test("A detaching delete still detaches the kept fill beside a dropped one")
    func removeDetachRewritesOnlyKeptFill() throws {
        let doc = try document("""
        {"id": "Use", "name": "Use", "type": "ref", "ref": "Scr01", "descendants": {
          "Ins0A/InsB/Hole2": {"children": [{"id": "Kin", "type": "ref", "ref": "Kay"}]},
          "InsB/Hole2": {"children": [{"id": "Kok", "type": "ref", "ref": "Kay"}]}}}
        """)
        let dropped = stored("Use", in: doc)["Ins0A/InsB/Hole2"]

        try remove("Kay", detach: true, in: doc)

        #expect(stored("Use", in: doc)["Ins0A/InsB/Hole2"] == dropped)
        let kept = try JSONEncoder().encode(#require(stored("Use", in: doc)["InsB/Hole2"]).properties)
        #expect(!String(decoding: kept, as: UTF8.self).contains("\"ref\""))
    }

    @Test("A dropped entry inside a filled instance's own map is left as written")
    func removeDetachBesideDroppedInnerEntry() throws {
        let doc = try document("""
        {"id": "Use", "name": "Use", "type": "ref", "ref": "Slot1", "descendants": {"Hole1": {"children": [
          {"id": "Wr", "type": "ref", "ref": "Wrap", "descendants": {
            "In/Hole/Fr": {"children": [{"id": "Kin", "type": "ref", "ref": "Kay"}]},
            "In/Hole": {"children": [{"id": "Kok", "type": "ref", "ref": "Kay"}]}}}]}}}
        """)

        try remove("Kay", detach: true, in: doc)

        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let data = try encoder.encode(#require(stored("Use", in: doc)["Hole1"]).properties)
        let text = String(decoding: data, as: UTF8.self)
        // The dropped entry's instance stands; the kept one's is detached.
        #expect(text.contains(#"{"id":"Kin","ref":"Kay","type":"ref"}"#), "\(text)")
        #expect(text.components(separatedBy: #""ref":"Kay""#).count == 2, "\(text)")
    }

    @Test("A refusing delete still counts an old-spelled fill")
    func removeRefusesBesideDroppedFill() throws {
        let doc = try document(Self.oldFill)

        #expect(throws: (any Error).self) { try remove("Kay", detach: false, in: doc) }
    }

    @Test("A slot insert succeeds beside an old-spelled key under the default content")
    func insertBesideDroppedKey() throws {
        let doc = try document("""
        {"id": "Use", "name": "Use", "type": "ref", "ref": "Wrap", "descendants": {
          "In/Fr/Gg": {"fill": "#0000FF"}, "In/Gg": {"opacity": 0.5}}}
        """)
        let dropped = stored("Use", in: doc)["In/Fr/Gg"]
        let node = try JSONDecoder().decode(
            PenNode.self, from: Data(#"{"id":"New1","type":"rectangle","width":5,"height":5}"#.utf8)
        )

        let plan = try EditPlanner.planInsert([node], into: "Use/In/Hole", in: doc)
        for operation in plan.operations {
            try doc.apply(operation)
        }

        let after = stored("Use", in: doc)
        #expect(after["In/Fr/Gg"] == dropped)
        // The kept key named default content, which the fill now holds.
        #expect(after["In/Gg"] == nil)
        #expect(after["In/Hole"] != nil)
    }

    private static let droppedInnerEntry = """
    {"id": "Use", "name": "Use", "type": "ref", "ref": "Slot1", "descendants": {"Hole1": {"children": [
      {"id": "Wr", "type": "ref", "ref": "Wrap", "descendants": {
        "In/Hole/Fr": {"children": [{"id": "Kin", "type": "ref", "ref": "Kay"}]}}}]}}}
    """

    @Test("A detaching delete does not report an instance under a dropped inner entry as detached")
    func removeDetachReportsOnlyDetached() throws {
        let doc = try document(Self.droppedInnerEntry + """
        , {"id": "Other", "name": "Other", "type": "ref", "ref": "Kay"}
        """)

        let result = try BatchApplier.applyOne(
            .rm(BatchOperation.RemoveOp(target: #require(NodeAddress("Kay")), components: .detach)), to: doc
        )

        let detached = try #require(result.divergences.first { $0.kind == .detachedInstances })
        #expect(detached.applied.hasPrefix("detaching 1 instance"), "\(detached.applied)")
        #expect(!detached.note.contains("Kin"), "\(detached.note)")
    }

    @Test("A detaching delete of a frame holding a component succeeds beside a dropped inner entry")
    func removeDetachOfHolderBesideDroppedInnerEntry() throws {
        let doc = try document("""
        {"id": "Shelf", "type": "frame", "children": [
          {"id": "Held", "type": "frame", "reusable": true, "width": 5, "height": 5}]},
        \(Self.droppedInnerEntry.replacingOccurrences(of: #""ref": "Kay""#, with: #""ref": "Held""#))
        """)
        let before = stored("Use", in: doc)

        try remove("Shelf", detach: true, in: doc)

        #expect(doc.nodes["Held"] == nil)
        #expect(stored("Use", in: doc) == before)
    }
}
