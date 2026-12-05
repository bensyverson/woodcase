//
//  ComponentDeleteReplacementTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Deleting a component counts the instances a stored ref's `descendants` writes by
/// replacing a node outright with a `type: ref` to it, which are no stored nodes and no
/// slot fill's children: a refusal lists each by expanded address, and a detaching
/// delete replaces each with its expansion one level, as an ordinary override.
@MainActor
struct ComponentDeleteReplacementTests {
    // MARK: - Fixture

    /// `Row` holds `Pin`, a text; `Outer` holds `row`, a `Row` instance. On the page,
    /// `Inst` replaces its `Pin` with a `Btn` instance; `Deep` replaces `row/Pin` (inside
    /// its nested `Row` instance) with one, written without an id; `Wrap` replaces its
    /// `Pin` with a `Card` instance whose fill holds a `Btn` (`B5`).
    private static let json = #"""
    {"version": "2.17", "children": [
      {"id": "Btn", "type": "frame", "name": "Btn", "reusable": true, "width": 40, "height": 20, "children": [
        {"id": "Label", "type": "text", "name": "Label", "content": "go"}]},
      {"id": "Row", "type": "frame", "name": "Row", "reusable": true, "width": 100, "height": 20, "children": [
        {"id": "Pin", "type": "text", "name": "Pin", "content": "pin"}]},
      {"id": "Outer", "type": "frame", "name": "Outer", "reusable": true, "width": 120, "height": 40, "children": [
        {"id": "row", "type": "ref", "name": "row", "ref": "Row"}]},
      {"id": "Card", "type": "frame", "name": "Card", "reusable": true, "width": 200, "height": 100, "children": [
        {"id": "Body", "name": "Body", "type": "frame", "slot": ["frame", "ref"], "width": 150, "height": 80}]},
      {"id": "Inst", "type": "ref", "name": "Inst", "ref": "Row", "descendants": {
        "Pin": {"id": "Pin", "type": "ref", "ref": "Btn", "name": "Swap"}}},
      {"id": "Deep", "type": "ref", "name": "Deep", "ref": "Outer", "descendants": {
        "row/Pin": {"type": "ref", "ref": "Btn"}}},
      {"id": "Wrap", "type": "ref", "name": "Wrap", "ref": "Row", "descendants": {
        "Pin": {"type": "ref", "ref": "Card", "descendants": {
          "Body": {"children": [{"id": "B5", "type": "ref", "name": "B5", "ref": "Btn"}]}}}}}
    ]}
    """#

    private func editable(peerID: PeerID? = nil) throws -> EditableDocument {
        let parsed = try PenParser.parse(Data(Self.json.utf8))
        if let peerID {
            return EditableDocument(from: parsed, peerID: peerID)
        }
        return EditableDocument(from: parsed)
    }

    private let deleteBtn = EditOperation.deleteNode(EditOperation.DeleteNode(nodeID: "Btn", instances: .detach))

    // MARK: - Helpers

    /// A stored ref's `descendants` entry.
    private func entry(_ key: String, of refID: String, in doc: EditableDocument) -> [String: AnyCodable]? {
        guard case let .ref(data)? = doc.nodes[refID]?.kind else { return nil }
        return data.descendants?[key]?.properties
    }

    /// One JSON value's string.
    private func string(_ value: AnyCodable?) -> String? {
        guard case let .string(string)? = value else { return nil }
        return string
    }

    /// The children a node JSON holds.
    private func children(_ value: AnyCodable?) -> [AnyCodable] {
        guard case let .array(children)? = value else { return [] }
        return children
    }

    /// Every `ref` a stored ref's `descendants` writes, at any depth, by component.
    private func refsWritten(in doc: EditableDocument) -> [String] {
        var refs: [String] = []
        func walk(_ node: [String: AnyCodable]) {
            if let ref = string(node["ref"]) {
                refs.append(ref)
            }
            for case let .dictionary(child) in children(node["children"]) {
                walk(child)
            }
            if case let .dictionary(map)? = node["descendants"] {
                for case let .dictionary(entry) in map.values {
                    walk(entry)
                }
            }
        }
        for node in doc.nodes.values {
            guard case let .ref(data) = node.kind else { continue }
            for entry in (data.descendants ?? [:]).values {
                walk(entry.properties)
            }
        }
        return refs
    }

    // MARK: - Refusal

    @Test("A refused delete lists every descendants replacement that is an instance of the component")
    func refusalListsReplacements() throws {
        let doc = try editable()
        let before = doc.materialize()

        #expect(throws: EditingError.componentHasInstances(
            componentID: "Btn",
            instanceIDs: ["Deep/row/Pin", "Inst/Pin", "Wrap/Pin/B5"]
        )) {
            try doc.apply(.deleteNode(EditOperation.DeleteNode(nodeID: "Btn")))
        }
        #expect(doc.materialize() == before)
    }

    @Test("The lookup of a component's instances in fills names the replacements")
    func lookupNamesReplacements() throws {
        let doc = try editable()
        #expect(doc.instanceIDsInFills(ofComponent: "Btn") == ["Deep/row/Pin", "Inst/Pin", "Wrap/Pin/B5"])
        #expect(doc.instanceIDsInFills(ofComponent: "Card") == ["Wrap/Pin"])

        var drawn: Set<String> = []
        var pending = doc.expandedDocument().0.pages[0].children
        while let node = pending.popLast() {
            drawn.insert(node.id)
            pending.append(contentsOf: node.kind.inlineChildren)
        }
        // An instance's address is its path; the root it expands to extends it by the
        // component root's id.
        #expect(
            drawn.isSuperset(of: ["Deep/row/Pin/Btn", "Inst/Pin/Btn", "Wrap/Pin/Card", "Wrap/Pin/B5/Btn"]),
            "each address is an instance the expansion draws"
        )
    }

    // MARK: - Detach

    @Test("A detaching delete replaces each replacement instance with its expansion one level")
    func detachingDeleteExpandsReplacements() throws {
        let doc = try editable()

        try doc.apply(deleteBtn)

        #expect(doc.nodes["Btn"] == nil)
        #expect(!refsWritten(in: doc).contains("Btn"))

        let inst = try #require(entry("Pin", of: "Inst", in: doc))
        #expect(string(inst["type"]) == "frame")
        #expect(inst["ref"] == nil)
        #expect(string(inst["id"]) == "Pin", "the replacement keeps the id it was written with")
        #expect(string(inst["name"]) == "Swap", "the instance's own overrides are baked in")
        guard case let .dictionary(label)? = children(inst["children"]).first else {
            Issue.record("the detached copy lost its label")
            return
        }
        #expect(string(label["content"]) == "go")

        let deep = try #require(entry("row/Pin", of: "Deep", in: doc))
        #expect(string(deep["type"]) == "frame")
        #expect(deep["id"] == nil, "a replacement written without an id stays without one")

        let wrap = try #require(entry("Pin", of: "Wrap", in: doc))
        #expect(string(wrap["ref"]) == "Card", "an instance of a surviving component stays linked")
    }

    @Test("The detached replacements draw the component's content in the expanded document")
    func detachedReplacementsDraw() throws {
        let doc = try editable()
        try doc.apply(deleteBtn)

        var drawn: [String: String] = [:]
        var pending = doc.expandedDocument().0.pages[0].children
        while let node = pending.popLast() {
            if case let .text(data) = node.kind, let content = data.content?.literalValue {
                drawn[node.id] = content
            }
            pending.append(contentsOf: node.kind.inlineChildren)
        }
        #expect(drawn.values.count(where: { $0 == "go" }) == 3)
    }

    @Test("The inverse of a detaching delete puts every replacement back")
    func inverseRestoresReplacements() throws {
        let doc = try editable()
        let before = doc.materialize()
        let inverse = try doc.prepareInverse(of: deleteBtn)

        try doc.apply(deleteBtn)
        #expect(!refsWritten(in: doc).contains("Btn"), "the delete detached the replacements")
        for step in inverse {
            try doc.apply(step)
        }

        #expect(doc.materialize() == before)
    }

    @Test("A collaborative detaching delete detaches the replacements on both peers")
    func collaborativeDeleteReplicates() throws {
        let peerA = try editable(peerID: PeerID(rawValue: "peerA"))
        let peerB = try editable(peerID: PeerID(rawValue: "peerB"))
        let before = peerA.materialize()
        let inverse = try peerA.prepareInverse(of: deleteBtn)

        let ops = try peerA.applyLocal(deleteBtn)
        peerB.applyRemote(ops)

        #expect(!refsWritten(in: peerA).contains("Btn"))
        #expect(peerB.materialize() == peerA.materialize())

        var undo: [CRDTOperation] = []
        for step in inverse {
            try undo.append(contentsOf: peerA.applyLocal(step))
        }
        peerB.applyRemote(undo)
        #expect(peerA.materialize() == before)
        #expect(peerB.materialize() == before)
    }

    @Test("A batch rm --detach detaches the replacements before deleting the component")
    func batchRemoveDetachesReplacements() throws {
        let doc = try editable()

        let report = try BatchApplier.apply(
            BatchOperation.decodeJSONL(#"{"op":"rm","target":"Btn","detach":true}"#), to: doc
        )

        #expect(report.lines.map(\.status) == [.applied])
        #expect(doc.nodes["Btn"] == nil)
        #expect(!refsWritten(in: doc).contains("Btn"))
    }
}
