//
//  ApplyLocalAtomicityTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A collaborative edit made of several primitives lands whole or not at all: one that
/// throws part way leaves the flat store and the CRDT as they were, so nothing is kept
/// that no peer was told of.
struct ApplyLocalAtomicityTests {
    /// A frame holding a component and, after it, an instance of it. Replacing the frame
    /// deletes its children one at a time, and the component's delete is refused.
    private static let json = """
    {"version": "2.21", "children": [
      {"id": "Box", "type": "frame", "name": "Box", "children": [
        {"id": "Txt", "type": "text", "content": "a"},
        {"id": "Kay", "type": "frame", "reusable": true},
        {"id": "Use", "type": "ref", "ref": "Kay"}]}
    ]}
    """

    private func document(_ peer: String) throws -> EditableDocument {
        try EditableDocument(from: PenParser.parse(Data(Self.json.utf8)), peerID: PeerID(rawValue: peer))
    }

    private func encoded(_ document: EditableDocument) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try String(decoding: encoder.encode(document.materialize()), as: UTF8.self)
    }

    @Test("A replace refused part way leaves the store and the CRDT as they were")
    func replaceRefusedPartWay() throws {
        let doc = try document("peer-ana")
        let peer = try document("peer-bo")
        let before = try encoded(doc)
        let snapshot = try #require(doc.crdtDocument).snapshot()
        let empty = PenNode(id: "Box", common: PenNodeCommon(name: "Box"), kind: .frame(PenNode.FrameData()))

        #expect(throws: EditingError.self) {
            _ = try doc.applyLocal(.replaceSubtree(.init(node: empty)))
        }

        #expect(try encoded(doc) == before)
        #expect(try #require(doc.crdtDocument).snapshot() == snapshot)

        let operations = try doc.applyLocal(.deleteNode(.init(nodeID: "Use")))
        #expect(peer.applyRemote(operations).isEmpty)
        #expect(try encoded(peer) == encoded(doc))
    }
}
