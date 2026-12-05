//
//  AliasDetachTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Detaching a reusable `ref` leaves it a component under its own id, its copy under new
/// ids, and moves every key that reached the old nodes through it onto the copy. Pen does
/// the same when it deletes the component an alias names (pen CLI 0.3.22, headless,
/// `Delete`, 2026-12-02).
struct AliasDetachTests {
    private static let json = """
    {"version": "2.21", "children": [
      {"id": "Kay", "name": "Kay", "type": "frame", "reusable": true, "width": 20, "height": 20, "fill": "#ff0000",
       "children": [{"id": "Dot", "name": "Dot", "type": "rectangle", "width": 5, "height": 5}]},
      {"id": "Aaa", "name": "Aaa", "type": "ref", "ref": "Kay"},
      {"id": "Ali", "name": "Zed", "type": "ref", "ref": "Kay", "reusable": true,
       "descendants": {"Dot": {"fill": "#00ff00"}}},
      {"id": "Use", "name": "Use", "type": "ref", "ref": "Ali",
       "descendants": {"Dot": {"width": 9}, "Nope/Dot": {"width": 3}}},
      {"id": "Bli", "name": "Bli", "type": "ref", "ref": "Ali", "reusable": true,
       "descendants": {"Dot": {"opacity": 0.5}}},
      {"id": "Us2", "name": "Us2", "type": "ref", "ref": "Bli", "descendants": {"Dot": {"height": 7}}},
      {"id": "Wrap", "name": "Wrap", "type": "frame", "reusable": true, "width": 40, "height": 40,
       "children": [{"id": "Nn", "name": "Nn", "type": "ref", "ref": "Ali", "descendants": {"Dot": {"x": 1}}}]},
      {"id": "Us3", "name": "Us3", "type": "ref", "ref": "Wrap", "descendants": {"Nn/Dot": {"y": 2}}},
      {"id": "Box", "name": "Box", "type": "frame", "reusable": true, "width": 80, "height": 30,
       "children": [{"id": "Hole", "name": "Hole", "type": "frame", "slot": [], "width": 80, "height": 30}]},
      {"id": "Us4", "name": "Us4", "type": "ref", "ref": "Box", "descendants": {"Hole": {"children": [
        {"id": "Wr", "type": "ref", "ref": "Ali", "descendants": {"Dot": {"width": 11}}}]}}},
      {"id": "Lnk", "type": "connection", "source": {"path": "Use/Dot", "anchor": "right"},
       "target": {"path": "Ali/Dot", "anchor": "left"}}
    ]}
    """

    private let author = Author(name: "ana", peerID: PeerID(rawValue: "peer-ana"))

    private func parsed() throws -> PenDocument {
        try PenParser.parse(Data(Self.json.utf8))
    }

    private func editable(collaborative: Bool, peer: String = "peer-ana") throws -> EditableDocument {
        if collaborative {
            return try EditableDocument(from: parsed(), peerID: PeerID(rawValue: peer))
        }
        return try EditableDocument(from: parsed())
    }

    private func removal(in document: EditableDocument) throws -> [EditOperation] {
        try BatchApplier.plan(
            .rm(BatchOperation.RemoveOp(target: #require(NodeAddress("Kay")), components: .detach)),
            in: document, tags: [:]
        ).operations
    }

    private func encoded(_ document: EditableDocument) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try String(decoding: encoder.encode(document.materialize()), as: UTF8.self)
    }

    private func refData(_ id: String, in document: EditableDocument) throws -> PenNode.RefData {
        guard case let .ref(data)? = document.nodes[id]?.kind else {
            throw EditingError.notARefNode(id: id)
        }
        return data
    }

    private func keys(_ id: String, in document: EditableDocument) throws -> Set<String> {
        try Set((refData(id, in: document).descendants ?? [:]).keys)
    }

    /// What an instance draws, its ids left out, since a copy takes new ones.
    private func drawing(of id: String, in document: EditableDocument) throws -> String {
        let expanded = PenRefExpander.expand(document.materialize())
        let node = try #require(expanded.pages[0].children.first { $0.id == id || $0.id.hasPrefix("\(id)/") })
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let text = try String(decoding: encoder.encode(node), as: UTF8.self)
        return text.replacing(/"id":"[^"]*",?/, with: "")
    }

    private static let instances = ["Use", "Us2", "Us3", "Us4"]

    private func drawings(_ document: EditableDocument) throws -> [String] {
        try Self.instances.map { try drawing(of: $0, in: document) }
    }

    /// The document after Kay is gone: the alias is a component holding the copy, and
    /// every key that reached `Dot` through it names the copy's node.
    private func expectDetached(_ document: EditableDocument, drawn: [String]) throws {
        #expect(document.nodes["Kay"] == nil)
        #expect(document.nodes["Aaa"] == nil)
        let alias = try #require(document.nodes["Ali"])
        #expect(alias.kind.typeName == "frame")
        #expect(alias.common.reusable == true)
        #expect(document.componentRegistry["Ali"] != nil)
        let copy = try #require(document.children["Ali"]?.first)
        #expect(copy != "Dot")
        #expect(try refData("Use", in: document).ref == "Ali")
        #expect(try keys("Use", in: document) == [copy, "Nope/Dot"])
        #expect(try keys("Bli", in: document) == [copy])
        #expect(try keys("Us2", in: document) == [copy])
        #expect(try keys("Nn", in: document) == [copy])
        #expect(try keys("Us3", in: document) == ["Nn/\(copy)"])
        let fill = try String(decoding: JSONEncoder().encode(refData("Us4", in: document).descendants), as: UTF8.self)
        #expect(fill.contains(copy) && !fill.contains("Dot"), "\(fill)")
        guard case let .connection(link)? = document.nodes["Lnk"]?.kind else {
            Issue.record("The connector is gone")
            return
        }
        #expect(link.source.path == "Use/\(copy)")
        #expect(link.target.path == copy)
        #expect(try drawings(document) == drawn)
    }

    @Test("A detaching delete leaves a placed alias a component", arguments: [false, true])
    func apply(collaborative: Bool) throws {
        let doc = try editable(collaborative: collaborative)
        let drawn = try drawings(doc)

        _ = try doc.applyLocal(.deleteNode(.init(nodeID: "Kay", instances: .detach)))

        try expectDetached(doc, drawn: drawn)
    }

    @Test("A peer converges on a detaching delete beside a placed alias")
    func peerConverges() throws {
        let doc = try editable(collaborative: true)
        let peer = try editable(collaborative: true, peer: "peer-bo")
        let drawn = try drawings(doc)

        let operations = try doc.applyLocal(.deleteNode(.init(nodeID: "Kay", instances: .detach)))

        #expect(peer.applyRemote(operations).isEmpty)
        try expectDetached(peer, drawn: drawn)
        #expect(try encoded(peer) == encoded(doc))
    }

    @Test("Undo restores the file and redo repeats the delete", arguments: [false, true])
    func undoAndRedo(collaborative: Bool) throws {
        let session = try DocumentSession(document: parsed(), author: author, collaborative: collaborative)
        let before = try encoded(session.document)
        let drawn = try drawings(session.document)
        _ = try session.submit(.local(LocalEdit(operations: removal(in: session.document))))
        try expectDetached(session.document, drawn: drawn)
        let after = try encoded(session.document)

        let undone = try session.submit(.undo)

        #expect(undone.kept.isEmpty && undone.unrestored.isEmpty, "\(undone.kept) \(undone.unrestored)")
        #expect(try encoded(session.document) == before)

        _ = try session.submit(.redo)

        #expect(try encoded(session.document) == after)
    }

    @Test("A single delete operation undoes through its prepared inverse")
    func preparedInverse() throws {
        let doc = try editable(collaborative: false)
        let before = try encoded(doc)
        let drawn = try drawings(doc)
        let delete = EditOperation.deleteNode(.init(nodeID: "Kay", instances: .detach))
        let inverse = try doc.prepareInverse(of: delete)
        try doc.apply(delete)
        try expectDetached(doc, drawn: drawn)

        for step in inverse {
            try doc.apply(step)
        }

        #expect(try encoded(doc) == before)
    }

    @Test("Detaching a placed alias keeps its instances on it", arguments: [false, true])
    func plainDetach(collaborative: Bool) throws {
        let doc = try editable(collaborative: collaborative)
        let drawn = try drawings(doc)

        _ = try doc.applyLocal(.detachRef(.init(refNodeID: "Ali")))

        #expect(doc.nodes["Ali"]?.common.reusable == true)
        let copy = try #require(doc.children["Ali"]?.first)
        #expect(try keys("Use", in: doc) == [copy, "Nope/Dot"])
        #expect(doc.nodes["Kay"] != nil)
        #expect(try drawings(doc) == drawn)
    }

    @Test("Keys through a nested instance of the copied component follow it, content ids unchanged")
    func nestedInstanceKeys() throws {
        let doc = try EditableDocument(from: PenParser.parse(Data("""
        {"version": "2.21", "children": [
          {"id": "Box", "type": "frame", "reusable": true, "width": 80, "height": 30, "children": [
            {"id": "Hole", "type": "frame", "slot": [], "width": 80, "height": 30}]},
          {"id": "Kay", "type": "frame", "reusable": true, "width": 90, "height": 40, "children": [
            {"id": "Inn", "type": "ref", "ref": "Box", "descendants": {"Hole": {"children": [
              {"id": "Inj", "type": "rectangle", "width": 5, "height": 5}]}}}]},
          {"id": "Ali", "type": "ref", "ref": "Kay", "reusable": true},
          {"id": "Use", "type": "ref", "ref": "Ali", "descendants":
            {"Inj": {"width": 9}, "Inn/Hole": {"height": 12}}}
        ]}
        """.utf8)))
        let drawn = try drawing(of: "Use", in: doc)

        _ = try doc.applyLocal(.deleteNode(.init(nodeID: "Kay", instances: .detach)))

        let copy = try #require(doc.children["Ali"]?.first)
        #expect(try keys("Use", in: doc) == ["Inj", "\(copy)/Hole"])
        #expect(try drawing(of: "Use", in: doc) == drawn)
        #expect(try !DocumentLinter.findings(in: doc).contains { $0.check == .overrideTargetNotFound })
    }

    /// What a second peer does while the first deletes Kay.
    private static let concurrent: [EditOperation] = [
        .deleteNode(.init(nodeID: "Kay", instances: .detach)),
        .overrideDescendant(.init(refNodeID: "Use", descendantID: "Dot", properties: ["height": .double(8)])),
        .detachRef(.init(refNodeID: "Ali")),
    ]

    @Test("Peers converge when one deletes while the other edits", arguments: concurrent)
    func concurrentEdits(other: EditOperation) throws {
        let doc = try editable(collaborative: true)
        let peer = try editable(collaborative: true, peer: "peer-bo")

        let ours = try doc.applyLocal(.deleteNode(.init(nodeID: "Kay", instances: .detach)))
        let theirs = try peer.applyLocal(other)
        _ = doc.applyRemote(theirs)
        _ = peer.applyRemote(ours)

        #expect(try encoded(peer) == encoded(doc))
        #expect(doc.nodes["Ali"]?.common.reusable == true)
    }
}
