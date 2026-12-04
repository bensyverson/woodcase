//
//  VariantCarriedValueTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A copy or a detach carries the variant values a file already holds, even ones its set
/// no longer declares; only a value the writer newly types is checked.
@MainActor
struct VariantCarriedValueTests {
    /// A set that has lost a value its variant `vc` and the ref `old` still say, held by
    /// a component (`card1`, placed as `cardi`) and by a plain frame (`plain`).
    private static let nodes = #"""
    {"type":"variants","id":"set01","name":"Chip","reusable":{"s":["a","b"]},"gap":10,"children":[
     {"type":"rectangle","id":"va","name":"A","reusable":{"s":"a"},"width":40,"height":20},
     {"type":"rectangle","id":"vb","name":"B","reusable":{"s":"b"},"width":50,"height":30},
     {"type":"rectangle","id":"vc","name":"C","reusable":{"s":"gone"},"width":50,"height":30}]},
    {"type":"frame","id":"card1","name":"Card","reusable":true,"layout":"none","width":90,"height":90,"children":[
     {"type":"ref","id":"old","name":"Old","ref":"set01","variant":{"s":"gone"}},
     {"type":"note","id":"nt","name":"Memo","reusable":true}]},
    {"type":"ref","id":"cardi","name":"Placed","ref":"card1"},
    {"type":"frame","id":"plain","name":"Plain","layout":"none","width":90,"height":90,"children":[
     {"type":"ref","id":"pold","name":"Old","ref":"set01","variant":{"s":"gone"}},
     {"type":"note","id":"pnt","name":"Memo","reusable":true}]},
    {"type":"frame","id":"host","name":"Host","reusable":true,"width":90,"height":90,"children":[
     {"type":"frame","id":"slot1","name":"Slot","slot":[],"width":90,"height":90}]},
    {"type":"ref","id":"hosti","name":"Hosted","ref":"host","descendants":{"slot1":{"children":[
     {"type":"ref","id":"sold","name":"Old","ref":"set01","variant":{"s":"gone"}}]}}},
    {"type":"frame","id":"board","name":"Board","width":300,"height":300,"layout":"vertical"}
    """#

    private static func editable(collaborative: Bool = false) throws -> EditableDocument {
        let document = try VariantFixture.editable(nodes)
        if collaborative {
            try document.makeCollaborative(peerID: PeerID(rawValue: "aaa"))
        }
        return document
    }

    /// The refs of a document asking the lost value, besides the ones it started with.
    private static func carried(in document: EditableDocument) -> [String] {
        document.nodes.values.compactMap { node -> String? in
            guard case let .ref(data) = node.kind, data.variant == ["s": "gone"], !["old", "pold"].contains(node.id) else {
                return nil
            }
            return node.id
        }
    }

    private static func copy(of id: String, in document: EditableDocument) throws -> PenNode {
        var taken = document.idsInUse
        return try BatchApplier.copied(document.materializeSubtree(rootID: id), taken: &taken).node
    }

    private static func run(_ line: String, on document: EditableDocument) throws -> BatchLineResult {
        let report = try BatchApplier.apply(BatchOperation.decodeJSONL(line), to: document)
        return try #require(report.lines.first)
    }

    @Test("Detaching an instance carries the values its component holds", arguments: [false, true])
    func detach(collaborative: Bool) throws {
        let document = try Self.editable(collaborative: collaborative)
        _ = try document.applyLocal(.detachRef(.init(refNodeID: "cardi")))
        #expect(Self.carried(in: document).count == 1)
    }

    @Test("detachRef carries them too")
    func detachResult() throws {
        let document = try Self.editable()
        _ = try document.detachRef(.init(refNodeID: "cardi"))
        #expect(Self.carried(in: document).count == 1)
    }

    @Test("A delete that detaches carries them", arguments: [false, true])
    func detachingDelete(collaborative: Bool) throws {
        let document = try Self.editable(collaborative: collaborative)
        _ = try document.applyLocal(.deleteNode(.init(nodeID: "card1", instances: .detach)))
        #expect(Self.carried(in: document).count == 1)
    }

    @Test("An insert said to be a copy carries them", arguments: [false, true])
    func carriedInsert(collaborative: Bool) throws {
        let document = try Self.editable(collaborative: collaborative)
        let copy = try Self.copy(of: "plain", in: document)
        _ = try document.applyLocal(.insertNode(.init(node: copy, pageID: nil, origin: .carried)))
        #expect(Self.carried(in: document).count == 1)
    }

    @Test("An insert that says nothing of its origin is authored, and checked", arguments: [false, true])
    func authoredInsert(collaborative: Bool) throws {
        let document = try Self.editable(collaborative: collaborative)
        let copy = try Self.copy(of: "plain", in: document)
        #expect(throws: EditingError.self) {
            _ = try document.applyLocal(.insertNode(.init(node: copy, pageID: nil)))
        }
    }

    @Test("cp carries them", arguments: ["plain", "card1", "vc"])
    func cp(source: String) throws {
        let document = try Self.editable()
        let result = try Self.run(#"{"op":"cp","source":"\#(source)","parent":"board"}"#, on: document)
        #expect(result.error == nil)
        #expect(!result.created.isEmpty)
    }

    @Test("cp of a variant into its own set carries its values")
    func cpWithinSet() throws {
        let document = try Self.editable()
        let result = try Self.run(#"{"op":"cp","source":"vc","parent":"set01"}"#, on: document)
        #expect(result.error == nil)
        #expect(document.childIDs(of: "set01").count == 4)
    }

    @Test("A value a cp line types on its copy is checked")
    func cpTypedValue() throws {
        let document = try Self.editable()
        let result = try Self.run(
            #"{"op":"cp","source":"plain","parent":"board","props":{"Old/kind.variant":{"s":"typed"}}}"#, on: document
        )
        #expect(result.error?.contains("typed") == true)
        #expect(document.childIDs(of: "board").isEmpty)
    }

    @Test("Moving slot content out to the canvas carries its values")
    func slotContentOut() throws {
        let document = try Self.editable()
        let layout = PenLayoutState(document: PenVariableResolver.resolve(document.expandedDocument().0))
        let plan = try EditPlanner.planMove(nodeIDs: ["hosti/sold"], into: "board", in: document, layout: layout)
        for operation in plan.operations {
            try document.apply(operation)
        }
        #expect(Self.carried(in: document) == document.childIDs(of: "board"))
    }

    @Test("Duplicate carries them", arguments: ["plain", "vc"])
    func duplicate(id: String) throws {
        let document = try Self.editable()
        for operation in try EditPlanner.planDuplicate(nodeIDs: [id], in: document).operations {
            try document.apply(operation)
        }
    }

    @Test("Paste carries what the document already holds")
    func paste() throws {
        let document = try Self.editable()
        let clip = try PenClip.extract(nodeIDs: ["plain"], from: document)
        for operation in try clip.plan(into: document, at: .inPlace).operations {
            try document.apply(operation)
        }
        #expect(!Self.carried(in: document).isEmpty)
    }

    /// Nothing marks a clip's stale value apart from one typed by hand, so a value its
    /// set stopped declaring does not travel into a document that holds it nowhere.
    @Test("Paste into another document refuses a value no set there declares")
    func pasteElsewhere() throws {
        let source = try Self.editable()
        let target = try VariantFixture.editable(#"{"type":"frame","id":"other","width":10,"height":10}"#)
        let clip = try PenClip.extract(nodeIDs: ["plain"], from: source)
        #expect(throws: EditingError.self) {
            for operation in try clip.plan(into: target, at: .inPlace).operations {
                try target.apply(operation)
            }
        }
    }

    @Test("A variant pasted out of its set does not take its axis values with it")
    func pastedVariant() throws {
        let document = try Self.editable()
        let clip = try PenClip.extract(nodeIDs: ["va"], from: document)
        let operations = try clip.plan(into: document, at: .inside(containerID: "board")).operations
        #expect(throws: EditingError.self) {
            for operation in operations {
                try document.apply(operation)
            }
        }
    }
}
