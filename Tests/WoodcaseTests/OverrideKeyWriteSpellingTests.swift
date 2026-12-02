//
//  OverrideKeyWriteSpellingTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A write addressed to a node by its place in the expansion is stored under the key Pen
/// keeps for it, and read back from there.
///
/// Pen 0.3.22 deletes any other spelling on save
/// (`project/2026-12-02-slot-override-keys-0.3.22.md`).
@MainActor
struct OverrideKeyWriteSpellingTests {
    /// `Scr` places `Ins`, an instance of `Outer`, and writes into its `Hole` slot a
    /// rectangle `Inj` and `Sub`, an instance of `Inner`, which has a slot `Deep` and a
    /// rectangle `Own`. `Chip` is a component to fill slots with.
    private func document(use descendants: String = "{}") throws -> EditableDocument {
        let json = """
        {"version": "2.21", "children": [
          {"id": "Chip", "name": "Chip", "type": "frame", "reusable": true, "width": 20, "height": 10, "layout": "none", "children": [
            {"id": "Pip", "name": "Pip", "type": "rectangle", "width": 5, "height": 5, "fill": "#FF0000"}]},
          {"id": "Inner", "type": "frame", "reusable": true, "width": 60, "height": 30, "layout": "none", "children": [
            {"id": "Deep", "name": "Deep", "type": "frame", "slot": [], "width": 30, "height": 20, "layout": "none"},
            {"id": "Own", "name": "Own", "type": "rectangle", "width": 10, "height": 10, "fill": "#FF0000"}]},
          {"id": "Outer", "type": "frame", "reusable": true, "width": 100, "height": 50, "layout": "none", "children": [
            {"id": "Hole", "name": "Hole", "type": "frame", "slot": [], "width": 90, "height": 40, "layout": "none"}]},
          {"id": "Scr", "type": "frame", "reusable": true, "width": 200, "height": 60, "layout": "none", "children": [
            {"id": "Ins", "name": "Ins", "type": "ref", "ref": "Outer", "descendants": {"Hole": {"children": [
              {"id": "Inj", "name": "Inj", "type": "rectangle", "width": 20, "height": 20, "fill": "#FF0000"},
              {"id": "Sub", "name": "Sub", "type": "ref", "ref": "Inner", "x": 30}]}}}]},
          {"id": "Use", "name": "Use", "type": "ref", "ref": "Scr", "descendants": \(descendants)}
        ]}
        """
        return try EditableDocument(from: PenParser.parse(Data(json.utf8)))
    }

    private func override(
        _ address: String, _ props: [String: AnyCodable] = [:], unset: [String] = [], in doc: EditableDocument
    ) throws {
        _ = try BatchApplier.applyOne(.override(BatchOperation.OverrideOp(
            target: #require(NodeAddress(address)), props: props, unset: unset
        )), to: doc)
    }

    private func stored(in doc: EditableDocument) -> [String: PenDescendantOverride] {
        guard case let .ref(data) = doc.nodes["Use"]?.kind else { return [:] }
        return data.descendants ?? [:]
    }

    private func fill(of id: String, in doc: EditableDocument) throws -> AnyCodable? {
        var pending = try [doc.expandRef(nodeID: "Use").expandedNode]
        while let next = pending.popLast() {
            if next.id == id {
                let json = try NodePropertyCodec.encode(next)
                guard case let .dictionary(object) = json else { return nil }
                return object["fill"]
            }
            pending.append(contentsOf: next.kind.inlineChildren)
        }
        return nil
    }

    nonisolated static let spellings = [
        ("Use/Ins/Inj", "Inj"),
        ("Use/Ins/Sub/Own", "Sub/Own"),
        ("Use/Ins/Hole", "Ins/Hole"),
    ]

    @Test("The stored key is Pen's, and the override draws", arguments: spellings)
    func storesPensKey(address: String, key: String) throws {
        let doc = try document()
        let property: [String: AnyCodable] = address.hasSuffix("Hole")
            ? ["fill": .string("#00FF00"), "opacity": .double(0.5)]
            : ["fill": .string("#00FF00")]

        try override(address, property, in: doc)

        #expect(Array(stored(in: doc).keys) == [key])
        #expect(try fill(of: address, in: doc) == .string("#00FF00"))
    }

    @Test("A second write merges into the stored entry, and unset removes from it")
    func mergesAndUnsets() throws {
        let doc = try document()

        try override("Use/Ins/Inj", ["fill": .string("#00FF00")], in: doc)
        try override("Use/Ins/Inj", ["opacity": .double(0.5)], in: doc)
        #expect(stored(in: doc)["Inj"]?.properties.keys.sorted() == ["fill", "opacity"])

        try override("Use/Ins/Inj", unset: ["fill", "opacity"], in: doc)
        #expect(stored(in: doc).isEmpty)
    }

    @Test("A read of the address shows the override stored under Pen's key")
    func readsPensKey() throws {
        let doc = try document(use: ##"{"Inj": {"fill": "#00FF00"}}"##)

        let inspection = try #require(doc.inspect(.instanceDescendant(refID: "Use", descendantKey: "Ins/Inj")))

        #expect(inspection.overrides.first { $0.key == "fill" }?.value == .string("#00FF00"))
    }

    @Test("A slot of an instance the component wrote into a slot is filled and read under Pen's key")
    func fillsAndReadsDeepSlot() throws {
        let doc = try document()
        let plan = try EditPlanner.planReplaceSlotContent(slotID: "Use/Ins/Sub/Deep", with: "Chip", in: doc)

        for operation in plan.operations {
            try doc.apply(operation)
        }

        #expect(Array(stored(in: doc).keys) == ["Sub/Deep"])
        #expect(doc.slot("Use/Ins/Sub/Deep")?.state == .filled)
        let placed = try #require(plan.placedIDs.first)
        let instance = String(placed.dropLast("/Chip".count))
        #expect(try fill(of: "\(instance)/Pip", in: doc) == .string("#FF0000"))

        try override(instance, ["opacity": .double(0.5)], in: doc)
        #expect(Array(stored(in: doc).keys) == ["Sub/Deep"])
    }

    @Test("Detaching an instance inside a fill stored under Pen's key maps ids by expansion path")
    func detachMapsExpansionPaths() throws {
        let doc = try document(use: ##"{"Sub/Deep": {"children": [{"id": "Held", "type": "ref", "ref": "Chip"}]}}"##)

        let plans = doc.fillDetaches(of: ["Chip"], outside: [], avoiding: doc.idsInUse)

        let mapped = try #require(plans.first { $0.override.refNodeID == "Use" })
        #expect(mapped.override.descendantID == "Sub/Deep")
        #expect(!mapped.endMapping.isEmpty)
        #expect(mapped.endMapping.keys.allSatisfy { $0.hasPrefix("Use/Ins/Sub/Held") }, "\(mapped.endMapping)")
    }

    @Test("A raw operation naming another spelling is refused")
    func rawOperationRefused() throws {
        let doc = try document()
        let operation = EditOperation.overrideDescendant(EditOperation.OverrideDescendant(
            refNodeID: "Use", descendantID: "Ins/Inj", properties: ["fill": .string("#00FF00")]
        ))

        let error = #expect(throws: EditingError.self) { try doc.apply(operation) }

        guard case .overrideTargetNotFound = error else {
            Issue.record("expected overrideTargetNotFound, got \(String(describing: error))")
            return
        }
        #expect(doc.penSpelling(ofDroppedKey: "Ins/Inj", ofInstance: "Use")?.key == "Inj")
        #expect(stored(in: doc).isEmpty)
    }

    @Test("A component root is no override key")
    func rootKeyRefusedAndNotDrawn() throws {
        let doc = try document(use: ##"{"Scr": {"opacity": 0.5}}"##)

        let findings = try DocumentLinter.findings(in: doc).filter { $0.check == .overrideTargetNotFound }
        #expect(findings.map(\.nodeID) == ["Use"])
        let root = try doc.expandRef(nodeID: "Use").expandedNode
        #expect(root.kind.inlineChildren.first?.common.opacity == nil)
        #expect(root.common.opacity == nil)
    }

    @Test("A stale spelling stays in the file, beside the write under Pen's key")
    func staleKeyIsPreserved() throws {
        let doc = try document(use: ##"{"Ins/Inj": {"fill": "#0000FF"}}"##)

        try override("Use/Ins/Inj", ["fill": .string("#00FF00")], in: doc)

        #expect(stored(in: doc).keys.sorted() == ["Inj", "Ins/Inj"])
        #expect(try fill(of: "Use/Ins/Inj", in: doc) == .string("#00FF00"))
    }

    nonisolated static let repeats = [
        ("Use/Sub/Title", "Sub/Title"),
        ("Use/Ins/Chp/Pip", "Chp/Pip"),
    ]

    @Test("An id a nested component repeats is not taken for the component's own", arguments: repeats)
    func repeatedIDKeepsItsPath(address: String, key: String) throws {
        let json = """
        {"version": "2.21", "children": [
          {"id": "Chip", "type": "frame", "reusable": true, "width": 20, "height": 10, "layout": "none", "children": [
            {"id": "Pip", "name": "Pip", "type": "rectangle", "width": 5, "height": 5, "fill": "#FF0000"},
            {"id": "Title", "name": "Title", "type": "rectangle", "width": 5, "height": 5, "fill": "#FF0000"}]},
          {"id": "Outer", "type": "frame", "reusable": true, "width": 100, "height": 50, "layout": "none", "children": [
            {"id": "Hole", "name": "Hole", "type": "frame", "slot": [], "width": 90, "height": 40, "layout": "none"}]},
          {"id": "Scr", "type": "frame", "reusable": true, "width": 200, "height": 60, "layout": "none", "children": [
            {"id": "Title", "name": "Title", "type": "rectangle", "width": 5, "height": 5, "fill": "#FF0000"},
            {"id": "Sub", "name": "Sub", "type": "ref", "ref": "Chip", "x": 120},
            {"id": "Ins", "name": "Ins", "type": "ref", "ref": "Outer", "descendants": {"Hole": {"children": [
              {"id": "Pip", "name": "Pip", "type": "rectangle", "width": 20, "height": 20, "fill": "#FF0000"},
              {"id": "Chp", "name": "Chp", "type": "ref", "ref": "Chip", "x": 30}]}}}]},
          {"id": "Use", "name": "Use", "type": "ref", "ref": "Scr"}
        ]}
        """
        let doc = try EditableDocument(from: PenParser.parse(Data(json.utf8)))

        try override(address, ["fill": .string("#00FF00")], in: doc)

        #expect(Array(stored(in: doc).keys) == [key])
        #expect(try fill(of: address, in: doc) == .string("#00FF00"))
    }
}
