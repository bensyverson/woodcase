//
//  AliasDeleteTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Deletes around alias components. What Pen draws and keeps here: pen CLI 0.3.22,
/// headless, 2026-12-02.
struct AliasDeleteTests {
    private func document(_ children: String, peer: PeerID? = nil) throws -> EditableDocument {
        let parsed = try PenParser.parse(Data("{\"version\": \"2.21\", \"children\": [\(children)]}".utf8))
        if let peer {
            return EditableDocument(from: parsed, peerID: peer)
        }
        return EditableDocument(from: parsed)
    }

    private func detachingRemoval(of id: String) throws -> BatchOperation {
        try .rm(BatchOperation.RemoveOp(target: #require(NodeAddress(id)), components: .detach))
    }

    private func descendants(of refID: String, in document: EditableDocument) throws -> String {
        guard case let .ref(data)? = document.nodes[refID]?.kind else { return "" }
        return try String(decoding: JSONEncoder().encode(data.descendants), as: UTF8.self)
    }

    @Test("A detaching delete reaches an instance written under a nested alias's own node")
    func nestedAlias() throws {
        let doc = try document("""
        {"id": "Held", "name": "Held", "type": "frame", "reusable": true, "width": 5, "height": 5},
        {"id": "Slot", "type": "frame", "reusable": true, "children": [{"id": "Hole", "type": "frame", "slot": []}]},
        {"id": "Ali", "type": "ref", "ref": "Slot", "reusable": true, "descendants":
          {"Hole": {"children": [{"id": "Xx", "type": "frame", "slot": []}]}}},
        {"id": "Wrap", "type": "frame", "reusable": true, "children": [{"id": "Nn", "type": "ref", "ref": "Ali"}]},
        {"id": "Use", "type": "ref", "ref": "Wrap", "descendants":
          {"Nn/Xx": {"children": [{"id": "Kin", "type": "ref", "ref": "Held"}]}}}
        """)

        _ = try BatchApplier.applyOne(detachingRemoval(of: "Held"), to: doc)

        // The copy keeps the component's name, so what must be gone is the instance.
        #expect(doc.nodes["Held"] == nil)
        #expect(doc.instanceIDsInFills(ofComponent: "Held").isEmpty)
        #expect(try descendants(of: "Use", in: doc).contains("\"type\":\"frame\""))
    }

    @Test("A detaching delete leaves a key naming a default node an alias replaced")
    func replacedDefault() throws {
        let doc = try document("""
        {"id": "Held", "name": "Held", "type": "frame", "reusable": true, "width": 5, "height": 5},
        {"id": "Slot", "type": "frame", "reusable": true, "children": [
          {"id": "Hole", "type": "frame", "slot": [], "children": [{"id": "Dflt", "type": "frame", "slot": []}]}]},
        {"id": "Ali", "type": "ref", "ref": "Slot", "reusable": true, "descendants":
          {"Hole": {"children": [{"id": "Yy", "type": "frame", "slot": []}]}}},
        {"id": "Use", "type": "ref", "ref": "Ali", "descendants":
          {"Dflt": {"children": [{"id": "Kin", "type": "ref", "ref": "Held"}]}}}
        """)
        let before = doc.nodes["Use"]

        _ = try BatchApplier.applyOne(detachingRemoval(of: "Held"), to: doc)

        #expect(doc.nodes["Use"] == before)
    }

    private static let nested = """
    {"id": "Held", "name": "Held", "type": "frame", "reusable": true, "width": 5, "height": 5},
    {"id": "Slot", "type": "frame", "reusable": true, "children": [
      {"id": "Hole", "type": "frame", "slot": [], "children": [{"id": "Dflt", "type": "frame", "slot": []}]}]},
    {"id": "Ali", "type": "ref", "ref": "Slot", "reusable": true, "descendants":
      {"Hole": {"children": [{"id": "Xx", "type": "frame", "slot": []}]}}},
    {"id": "Bli", "type": "ref", "ref": "Ali", "reusable": true},
    {"id": "Wrap", "type": "frame", "reusable": true, "children": [{"id": "Nn", "type": "ref", "ref": "Bli"}]}
    """

    private func nestedUse(_ key: String) -> String {
        """
        \(Self.nested), {"id": "Use", "type": "ref", "ref": "Wrap", "descendants":
          {"\(key)": {"children": [{"id": "Kin", "type": "ref", "ref": "Held"}]}}}
        """
    }

    private func expandedIDs(_ children: String) throws -> Set<String> {
        let parsed = try PenParser.parse(Data("{\"version\": \"2.21\", \"children\": [\(children)]}".utf8))
        var ids: Set<String> = []
        var pending = PenRefExpander.expand(parsed).pages[0].children
        while let node = pending.popLast() {
            ids.insert(node.id)
            pending.append(contentsOf: node.kind.inlineChildren)
        }
        return ids
    }

    @Test("The expansion draws what a key writes on a node of a nested alias chain")
    func nestedAliasDraws() throws {
        let ids = try expandedIDs(nestedUse("Nn/Xx"))

        #expect(ids.contains { $0.hasSuffix("/Kin/Held") }, "\(ids.sorted())")
    }

    @Test("A key naming a default node a nested alias replaced draws nothing and stays")
    func nestedReplacedDefault() throws {
        let doc = try document(nestedUse("Nn/Dflt"))
        let before = doc.nodes["Use"]

        _ = try BatchApplier.applyOne(detachingRemoval(of: "Held"), to: doc)

        #expect(try !expandedIDs(nestedUse("Nn/Dflt")).contains { $0.hasSuffix("/Kin/Held") })
        #expect(doc.nodes["Use"] == before)
    }

    private static let replacedDefaultUses = [
        """
        {"id": "Use", "type": "ref", "ref": "Ali", "descendants":
          {"Dflt": {"children": [{"id": "Kin", "type": "ref", "ref": "Held"}]}}}
        """,
        """
        {"id": "Box", "type": "frame", "reusable": true, "children": [{"id": "Bh", "type": "frame", "slot": []}]},
        {"id": "Use", "type": "ref", "ref": "Box", "descendants": {"Bh": {"children": [
          {"id": "Wr", "type": "ref", "ref": "Ali", "descendants":
            {"Dflt": {"children": [{"id": "Kin", "type": "ref", "ref": "Held"}]}}}]}}}
        """,
    ]

    private static let replacing = """
    {"id": "Shelf", "type": "frame", "children": [
      {"id": "Held", "name": "Held", "type": "frame", "reusable": true, "width": 5, "height": 5}]},
    {"id": "Slot", "type": "frame", "reusable": true, "children": [
      {"id": "Hole", "type": "frame", "slot": [], "children": [{"id": "Dflt", "type": "frame", "slot": []}]}]},
    {"id": "Ali", "type": "ref", "ref": "Slot", "reusable": true, "descendants":
      {"Hole": {"children": [{"id": "Yy", "type": "frame", "slot": []}]}}}
    """

    @Test("Deleting a dropped entry's component, or its holder, leaves the entry", arguments: replacedDefaultUses, ["Held", "Shelf"])
    func droppedUnderReplacedDefault(use: String, target: String) throws {
        let doc = try document("\(Self.replacing), \(use)")
        let before = doc.nodes["Use"]

        let result = try BatchApplier.applyOne(detachingRemoval(of: target), to: doc)

        #expect(doc.nodes["Held"] == nil)
        #expect(doc.nodes["Use"] == before)
        #expect(!result.divergences.contains { $0.kind == .detachedInstances }, "\(result.divergences)")
    }

    @Test("A write under a default node an alias replaced is refused")
    func writeUnderReplacedDefault() throws {
        let doc = try document("\(Self.replacing), {\"id\": \"Use\", \"type\": \"ref\", \"ref\": \"Ali\"}")

        #expect(throws: EditingError.self) {
            try doc.apply(.overrideDescendant(.init(refNodeID: "Use", descendantID: "Dflt", properties: ["opacity": .double(0.5)])))
        }
        try doc.apply(.overrideDescendant(.init(refNodeID: "Use", descendantID: "Yy", properties: ["opacity": .double(0.5)])))
    }

    @Test("Lint reports a key naming a default node an alias replaced")
    func lintReplacedDefault() throws {
        let doc = try document("\(Self.replacing), \(Self.replacedDefaultUses[0])")

        let findings = try DocumentLinter.findings(in: doc)

        #expect(findings.contains { $0.check == .overrideTargetNotFound && $0.nodeID == "Use" }, "\(findings)")
    }

    /// A component, a plain instance of it, and a reusable alias of it that is itself
    /// placed.
    private static let placedAlias = """
    {"id": "Kay", "name": "Kay", "type": "frame", "reusable": true, "width": 20, "height": 20},
    {"id": "Aaa", "name": "Aaa", "type": "ref", "ref": "Kay"},
    {"id": "Ali", "name": "Zed", "type": "ref", "ref": "Kay", "reusable": true},
    {"id": "Use", "name": "Use", "type": "ref", "ref": "Ali"}
    """

    @Test("A collaborative detaching delete beside a placed alias lands whole")
    func collaborativePlacedAlias() throws {
        let doc = try document(Self.placedAlias, peer: PeerID(rawValue: "peer-ana"))

        _ = try doc.applyLocal(.deleteNode(.init(nodeID: "Kay", instances: .detach)))

        #expect(doc.nodes["Kay"] == nil)
    }

    @Test("Redo repeats a detaching delete beside a placed alias")
    func redoPlacedAlias() throws {
        let parsed = try PenParser.parse(Data("{\"version\": \"2.21\", \"children\": [\(Self.placedAlias)]}".utf8))
        let author = Author(name: "ana", peerID: PeerID(rawValue: "peer-ana"))
        let session = DocumentSession(document: parsed, author: author, collaborative: false)
        let operations = try BatchApplier.plan(detachingRemoval(of: "Kay"), in: session.document, tags: [:]).operations
        _ = try session.submit(.local(LocalEdit(operations: operations)))
        _ = try session.submit(.undo)

        _ = try session.submit(.redo)

        #expect(session.document.nodes["Kay"] == nil)
    }
}
