//
//  DetachFillAddressProbeTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Shapes where ``DetachRekey``'s search for a fill's node by id, and the order a delete
/// detaches in (``EditableDocument/detachOrder(of:)``), could pick the wrong node: each
/// delete must keep every drawing, write no id twice, leave no key naming nothing, send a
/// peer to the same bytes and undo to the original.
@MainActor
struct DetachFillAddressProbeTests {
    private typealias Fixture = RepointDetachFixture

    private static let box = """
    {"id": "Box", "type": "frame", "reusable": true, "children": [
      {"id": "Hol", "type": "frame", "slot": [], "width": 100, "height": 40}]}
    """

    private static func check(_ body: String, deleting target: String, themed: Bool = false, keepsDrawings: Bool = true) throws {
        let json = "{\"version\": \"2.26\", \"children\": [\(box), \(body)]}"
        let document = try Fixture.editable(json)
        let drawn = try Fixture.drawings(document)
        #expect(!drawn.isEmpty)
        #expect(try Fixture.duplicateIDs(document).isEmpty)
        #expect(try DocumentLinter.findings(in: document).allSatisfy { $0.check != .overrideTargetNotFound })
        let before = try Fixture.encoded(document)
        let peerSource = try Fixture.editable(json, collaborative: true)
        let sender = peerSource
        let receiver = try {
            let seed = try PenParser.parse(Data(json.utf8))
            return EditableDocument(from: seed, peerID: PeerID(rawValue: "peer-bo"))
        }()
        var inverses: [[EditOperation]] = []
        if themed {
            let plan = try EditPlanner.planDelete(
                nodeIDs: [target], components: .detach, in: document,
                layout: SlotScreenFixture.layout(of: document), theme: ["m": "loose"]
            )
            for operation in plan.operations {
                try inverses.append(document.prepareInverse(of: operation))
                try document.apply(operation)
            }
        } else {
            let delete = EditOperation.deleteNode(.init(nodeID: target, instances: .detach))
            try inverses.append(document.prepareInverse(of: delete))
            try document.apply(delete)
            let sent = try sender.applyLocal(delete)
            #expect(receiver.applyRemote(sent).isEmpty)
            #expect(try Fixture.encoded(receiver) == Fixture.encoded(sender))
        }
        if keepsDrawings {
            try Fixture.expectSameDrawings(document, as: drawn)
        } else {
            #expect(try !Fixture.encoded(document).contains("\"ref\": \"\(target)\""))
            #expect(try Fixture.duplicateIDs(document).isEmpty)
        }
        for step in inverses.reversed().flatMap(\.self) {
            try document.apply(step)
        }
        #expect(try Fixture.encoded(document) == before)
    }

    /// `Leaf` is a suffix of `MyLeaf`, written in one fill.
    @Test("A written id that ends another id is not mistaken for it")
    func suffixID() throws {
        try Self.check(#"""
        {"id": "K1", "type": "frame", "reusable": true, "width": 50, "height": 30, "children": [
          {"id": "N3x", "type": "ref", "ref": "Box", "descendants": {"Hol": {"children": [
            {"id": "Fil", "type": "frame", "width": 50, "height": 30, "children": [
              {"id": "MyLeaf", "type": "text", "content": "m"},
              {"id": "Leaf", "type": "text", "content": "l"}]}]}}}]},
        {"id": "K4", "type": "frame", "reusable": true, "width": 50, "height": 30, "children": [
          {"id": "N22x", "type": "ref", "ref": "K1"},
          {"id": "N24x", "type": "ref", "ref": "K1"}]},
        {"id": "U3", "type": "ref", "ref": "K4", "descendants": {
          "N24x/N3x/Leaf": {"content": "O3"}, "N24x/N3x/MyLeaf": {"content": "O4"},
          "N22x/N3x/MyLeaf": {"content": "O5"}}}
        """#, deleting: "K1")
    }

    @Test("Two fills under one holder keep their own keys")
    func twoFills() throws {
        try Self.check(#"""
        {"id": "K1", "type": "frame", "reusable": true, "width": 50, "height": 30, "children": [
          {"id": "N3x", "type": "ref", "ref": "Box", "descendants": {"Hol": {"children": [
            {"id": "FilA", "type": "frame", "width": 50, "height": 30, "children": [
              {"id": "LeafA", "type": "text", "content": "a"}]},
            {"id": "FilB", "type": "frame", "width": 50, "height": 30, "children": [
              {"id": "LeafB", "type": "text", "content": "b"}]}]}}}]},
        {"id": "K4", "type": "frame", "reusable": true, "width": 50, "height": 30, "children": [
          {"id": "N22x", "type": "ref", "ref": "K1"},
          {"id": "N24x", "type": "ref", "ref": "K1"}]},
        {"id": "U3", "type": "ref", "ref": "K4", "descendants": {
          "N24x/N3x/LeafA": {"content": "O3"}, "N24x/N3x/LeafB": {"content": "O4"}}}
        """#, deleting: "K1")
    }

    @Test("A fill inside a fill keeps the keys the component addresses")
    func nestedFills() throws {
        try Self.check(#"""
        {"id": "K1", "type": "frame", "reusable": true, "width": 50, "height": 30, "children": [
          {"id": "N3x", "type": "ref", "ref": "Box", "descendants": {"Hol": {"children": [
            {"id": "Fil", "type": "frame", "width": 50, "height": 30, "children": [
              {"id": "Leaf", "type": "text", "content": "a"},
              {"id": "Mid", "type": "ref", "ref": "Box", "descendants": {"Hol": {"children": [
                {"id": "Fi2", "type": "frame", "width": 5, "height": 5, "children": [
                  {"id": "Lf2", "type": "text", "content": "b"}]}]}}}]}]}}}]},
        {"id": "K4", "type": "frame", "reusable": true, "width": 50, "height": 30, "children": [
          {"id": "N22x", "type": "ref", "ref": "K1"},
          {"id": "N24x", "type": "ref", "ref": "K1"}]},
        {"id": "U3", "type": "ref", "ref": "K4", "descendants": {
          "N24x/N3x/Leaf": {"content": "O3"}, "N24x/N3x/Mid": {"opacity": 0.5}}}
        """#, deleting: "K1")
    }

    /// The expander leaves a ref written inside a replacement unexpanded, so the document
    /// starts with a ref in its drawing; what the delete must still do is leave no ref to `K0`.
    @Test("A ref nested in an alias's replacement is detached with the alias")
    func storedRefInAlias() throws {
        try Self.check(#"""
        {"id": "K0", "type": "frame", "reusable": true, "width": 50, "height": 30, "children": [
          {"id": "N1x", "type": "text", "content": "t0"}]},
        {"id": "K1", "type": "ref", "reusable": true, "ref": "K0", "descendants": {
          "N1x": {"type": "frame", "id": "R", "width": 20, "height": 20, "children": [
            {"id": "Q", "type": "ref", "ref": "K0"}]}}},
        {"id": "U0", "type": "ref", "ref": "K1"}
        """#, deleting: "K0", keepsDrawings: false)
    }

    @Test("Aliases of aliases, one repointed onto another, delete in either document order")
    func aliasChain() throws {
        for swapped in [false, true] {
            let aliases = [
                #"{"id": "K1", "type": "ref", "reusable": true, "ref": "K0"}"#,
                #"{"id": "K2", "type": "ref", "reusable": true, "ref": "K1"}"#,
            ]
            try Self.check(#"""
            {"id": "K0", "type": "frame", "reusable": true, "width": 50, "height": 30, "children": [
              {"id": "N1x", "type": "text", "content": "t0"}]},
            \#((swapped ? aliases.reversed() : aliases).joined(separator: ","))
            ,
            {"id": "K3", "type": "frame", "reusable": true, "width": 50, "height": 30, "children": [
              {"id": "N13x", "type": "ref", "ref": "K0", "descendants": {
                "N1x": {"type": "frame", "id": "N14x", "width": 7, "height": 7}}}]},
            {"id": "U0", "type": "ref", "ref": "K3", "descendants": {"N13x": {"ref": "K2"}}},
            {"id": "U1", "type": "ref", "ref": "K2"}
            """#, deleting: "K0")
        }
    }

    @Test("A themed delete detaches the alias last too")
    func themedAlias() throws {
        try Self.check(#"""
        {"id": "K0", "type": "frame", "reusable": true, "width": 50, "height": 30, "children": [
          {"id": "N1x", "type": "text", "content": "t0"}]},
        {"id": "K1", "type": "ref", "reusable": true, "ref": "K0"},
        {"id": "K3", "type": "frame", "reusable": true, "width": 50, "height": 30, "children": [
          {"id": "N13x", "type": "ref", "ref": "K0", "descendants": {
            "N1x": {"type": "frame", "id": "N14x", "width": 7, "height": 7}}}]},
        {"id": "U0", "type": "ref", "ref": "K3", "descendants": {"N13x": {"ref": "K1"}}}
        """#, deleting: "K0", themed: true)
    }
}
