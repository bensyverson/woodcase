//
//  NativeDashRemovalTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Removing a dash a file writes natively leaves the node its file reads back as, undoing
/// the removal restores the native key, and a dash written afterwards is native too.
@MainActor
struct NativeDashRemovalTests {
    private nonisolated static let file = Data(##"""
    {"version":"2.26","children":[{"type":"page","id":"page","name":"Page 1","children":[
     {"type":"rectangle","id":"Rct01","name":"R","width":10,"height":10,"stroke":"#000000","strokeWidth":1,"strokeDash":[8,4]}]}]}
    """##.utf8)

    private static let removal = EditOperation.setProperties(.init(nodeID: "Rct01", properties: ["kind.strokeDash": .null]))

    private static let other: AnyCodable = .array([.int(1), .int(1)])

    private func document() throws -> EditableDocument {
        try EditableDocument(from: PenParser.parse(Self.file))
    }

    private func replica(_ peer: String) throws -> EditableDocument {
        try EditableDocument(from: PenParser.parse(Self.file), peerID: PeerID(rawValue: peer))
    }

    private func text(_ document: EditableDocument) throws -> String {
        try PenParser.encodeToString(document.materialize())
    }

    private func reread(_ document: EditableDocument) throws -> EditableDocument {
        try EditableDocument(from: PenParser.parse(Data(text(document).utf8)))
    }

    @Test("The node left by a removal is the one its file reads back as")
    func removalMatchesReread() throws {
        let document = try document()
        try document.apply(Self.removal)
        #expect(try document.node(id: "Rct01") == reread(document).node(id: "Rct01"))
    }

    @Test("The guarded steps an activity row keeps restore the native key on a reread file")
    func granularUndoAfterSave() throws {
        let document = try document()
        let before = try text(document)
        let steps = try document.granularInverse(of: Self.removal)
        try document.apply(Self.removal.normalized(in: document))
        let saved = try reread(document)
        for step in steps {
            try saved.apply(JSONDecoder().decode(EditOperation.self, from: JSONEncoder().encode(step.operation)))
        }
        #expect(try text(saved) == before)
    }

    @Test("A session undoes, redoes and undoes a removal, the dash native throughout")
    func sessionUndoRedo() throws {
        let session = try DocumentSession(
            document: PenParser.parse(Self.file), author: Author(name: "ana", peerID: PeerID(rawValue: "ana"))
        )
        let before = try text(session.document)
        try session.submit(.local(LocalEdit(operations: [Self.removal])))
        let removed = try text(session.document)
        #expect(try session.document.node(id: "Rct01") == reread(session.document).node(id: "Rct01"))
        try session.submit(.undo)
        #expect(try text(session.document) == before)
        try session.submit(.redo)
        #expect(try text(session.document) == removed)
        #expect(try session.document.node(id: "Rct01") == reread(session.document).node(id: "Rct01"))
        try session.submit(.undo)
        #expect(try text(session.document) == before)
    }

    @Test("A whole-struct common write that removes the dash is undone to the native key")
    func updateCommon() throws {
        let document = try document()
        let before = try text(document)
        var common = try #require(document.node(id: "Rct01")).common
        common.metadata = nil
        let removal = EditOperation.updateCommon(.init(nodeID: "Rct01", common: common))
        let inverse = try document.prepareInverse(of: removal)
        try document.apply(removal)
        #expect(try document.node(id: "Rct01") == reread(document).node(id: "Rct01"))
        let saved = try reread(document)
        for step in inverse {
            try saved.apply(step)
        }
        #expect(try text(saved) == before)
    }

    @Test("Replicas converge on a removal and its undo", arguments: [false, true])
    func replicatedUndo(wholeStruct: Bool) throws {
        let (donor, peer) = try (replica("a"), replica("b"))
        var removal = Self.removal
        if wholeStruct {
            var common = try #require(donor.node(id: "Rct01")).common
            common.metadata = nil
            removal = .updateCommon(.init(nodeID: "Rct01", common: common))
        }
        let inverse = try donor.prepareInverse(of: removal)
        try peer.applyRemote(donor.applyLocal(removal))
        #expect(peer.node(id: "Rct01") == donor.node(id: "Rct01"))
        #expect(try donor.node(id: "Rct01") == reread(donor).node(id: "Rct01"))
        for step in inverse {
            try peer.applyRemote(donor.applyLocal(step))
        }
        #expect(try text(donor) == text(replica("c")))
        #expect(try text(peer) == text(donor))
    }

    @Test("A new value that wins over a concurrent removal is written natively on every replica")
    func concurrent() throws {
        let (first, second) = try (replica("a"), replica("b"))
        let removed = try first.applyLocal(Self.removal)
        // Later writes of another property put the new value after the removal.
        var written: [CRDTOperation] = []
        for name in ["S", "T", "U"] {
            written += try second.applyLocal(.setProperties(.init(nodeID: "Rct01", properties: ["common.name": .string(name)])))
        }
        written += try second.applyLocal(.setProperties(.init(nodeID: "Rct01", properties: ["kind.strokeDash": Self.other])))
        first.applyRemote(written)
        second.applyRemote(removed)
        #expect(try text(first) == text(second))
        #expect(first.node(id: "Rct01")?.strokeDash?.lengths == [1, 1])
        #expect(try text(first) == text(reread(first)))
        #expect(try text(first).contains(#""strokeDash":[1,1]"#))
        #expect(try !text(first).contains("woodcase"))
    }
}
