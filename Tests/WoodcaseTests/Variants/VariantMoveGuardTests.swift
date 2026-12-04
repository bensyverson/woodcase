//
//  VariantMoveGuardTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A move is refused when it would leave a variant's axis values outside every set, or
/// in a set that does not declare them, as the other writes of such values are.
@MainActor
struct VariantMoveGuardTests {
    private static let nodes = #"""
    {"type":"variants","id":"set01","name":"Chip","reusable":{"s":["a","b"]},"gap":10,"children":[
     {"type":"rectangle","id":"va","name":"A","reusable":{"s":"a"},"width":40,"height":20},
     {"type":"rectangle","id":"vb","name":"B","reusable":{"s":"b"},"width":50,"height":30},
     {"type":"rectangle","id":"any","name":"Any","reusable":true,"width":50,"height":30},
     {"type":"group","id":"wrap","name":"Wrap","children":[
      {"type":"rectangle","id":"vw","name":"W","reusable":{"s":"b"},"width":5,"height":5}]}]},
    {"type":"variants","id":"set02","name":"Other","reusable":{"s":["b"]},"children":[
     {"type":"rectangle","id":"ob","name":"B2","reusable":{"s":"b"},"width":9,"height":9},
     {"type":"rectangle","id":"old","name":"Stale","reusable":{"s":"a"},"width":9,"height":9}]},
    {"type":"rectangle","id":"loose","name":"Loose","reusable":{"s":"a"},"width":9,"height":9},
    {"type":"frame","id":"host","name":"Host","reusable":true,"width":90,"height":90,"children":[
     {"type":"frame","id":"slot1","name":"Slot","slot":[],"width":90,"height":90}]},
    {"type":"ref","id":"hosti","name":"Hosted","ref":"host"},
    {"type":"frame","id":"board","name":"Board","width":300,"height":300,"layout":"vertical"}
    """#

    private static func editable(collaborative: Bool = false) throws -> EditableDocument {
        let document = try VariantFixture.editable(nodes)
        if collaborative {
            try document.makeCollaborative(peerID: PeerID(rawValue: "aaa"))
        }
        return document
    }

    private static func move(_ id: String, into parent: String?) -> EditOperation {
        .moveNode(EditOperation.MoveNode(nodeID: id, newParentID: parent, pageID: nil))
    }

    @Test(
        "A move that strands axis values is refused, the document unchanged",
        arguments: [
            ("vb", String?.none), ("vb", "board"), ("wrap", "board"), ("vw", nil), ("va", "set02"),
        ],
        [false, true]
    )
    func refused(move: (id: String, parent: String?), collaborative: Bool) throws {
        let document = try Self.editable(collaborative: collaborative)
        let before = document.materialize()
        #expect(throws: EditingError.self) {
            _ = try document.applyLocal(Self.move(move.id, into: move.parent))
        }
        #expect(document.materialize() == before)
    }

    @Test(
        "A move that leaves every value as readable as it was applies",
        arguments: [
            ("vb", "set02"), ("vb", "wrap"), ("vw", "set01"), ("set01", "board"), ("any", "board"),
            ("loose", "board"), ("old", "set02"),
        ]
    )
    func allowed(id: String, parent: String) throws {
        let document = try Self.editable()
        try document.apply(Self.move(id, into: parent))
        #expect(document.parentID(of: id) == parent)
    }

    @Test("mv, from the command line or a script, is refused", arguments: ["document", "board"])
    func batch(parent: String) throws {
        let document = try Self.editable()
        let line = #"{"op":"mv","target":"vb","parent":"\#(parent)"}"#
        let report = try BatchApplier.apply(BatchOperation.decodeJSONL(line), to: document)
        let error = try #require(report.lines.first?.error)
        #expect(error.contains("set"))
        #expect(document.parentID(of: "vb") == "set01")
    }

    @Test("A planned move into a slot is refused")
    func intoSlot() throws {
        let document = try Self.editable()
        let layout = PenLayoutState(document: PenVariableResolver.resolve(document.expandedDocument().0))
        #expect(throws: EditRefusal.self) {
            try EditPlanner.planMove(nodeIDs: ["vb"], into: "hosti/slot1", in: document, layout: layout)
        }
    }

    @Test("Ungrouping a set is refused")
    func ungroup() throws {
        let document = try Self.editable()
        let layout = PenLayoutState(document: PenVariableResolver.resolve(document.expandedDocument().0))
        let operations = try EditPlanner.planUngroup(groupID: "set01", in: document, layout: layout)
        #expect(throws: EditingError.self) {
            try document.apply(operations[0])
        }
    }

    @Test("A delete that keeps a variant used elsewhere moves its whole set", arguments: ["set01", "outer"])
    func keeping(target: String) throws {
        let document = try VariantFixture.editable(
            #"{"type":"frame","id":"outer","width":300,"height":300,"children":["# + VariantFixture.set + #"]},"#
                + #"{"type":"ref","id":"inst1","ref":"vb"}"#
        )
        let layout = PenLayoutState(document: PenVariableResolver.resolve(document.expandedDocument().0))
        let plan = try EditPlanner.planDelete(nodeIDs: [target], components: .move, in: document, layout: layout)
        for operation in plan.operations {
            try document.apply(operation)
        }
        #expect(document.parentID(of: "set01") == nil)
        #expect(document.parentID(of: "vb") == "set01")
    }

    @Test("Undo and redo move values back to where they were not declared", arguments: [false, true])
    func undo(collaborative: Bool) throws {
        let session = try DocumentSession(
            document: VariantProbe.parse(Self.nodes), author: Author(name: "ana", peerID: PeerID(rawValue: "aaa")),
            file: nil, collaborative: collaborative
        )
        // `old` is stale where it is and readable where it goes: undo returns it to stale.
        try session.submit(.local(LocalEdit(operations: [Self.move("old", into: "set01")])))
        try session.submit(.undo)
        #expect(session.document.parentID(of: "old") == "set02")
        try session.submit(.redo)
        #expect(session.document.parentID(of: "old") == "set01")
    }

    @Test("A merge follows a file that moved a variant out of its set")
    func merge() throws {
        let theirs = Self.nodes.replacingOccurrences(
            of: #" {"type":"rectangle","id":"vb","name":"B","reusable":{"s":"b"},"width":50,"height":30},"#, with: ""
        ) + #",{"type":"rectangle","id":"vb","name":"B","reusable":{"s":"b"},"width":50,"height":30}"#
        let session = try DocumentSession(
            document: VariantProbe.parse(Self.nodes), author: Author(name: "ana", peerID: PeerID(rawValue: "aaa")),
            file: nil, collaborative: false, merger: ThreeWayMerger()
        )
        try session.submit(.file(VariantFixture.editable(theirs).materialize(), author: nil))
        #expect(session.document.parentID(of: "vb") == nil)
    }
}
