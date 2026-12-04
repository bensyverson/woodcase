//
//  ThemedFillDeleteTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Themed deletes of slot-fill instances: nested fills, fills inside components and
/// connectors into a fill's instance. Each leaves no ref to the deleted component, replicates
/// to a peer as the same bytes, and undoes to the original.
@MainActor
@Suite("Themed fill deletes")
struct ThemedFillDeleteTests {
    private static func make(_ body: String, peer: String? = nil) throws -> EditableDocument {
        let json = #"""
        {"version":"2.26","themes":{"m":["tight","loose"]},"variables":{"gap":{"type":"number","value":[
         {"value":10,"theme":{"m":"tight"}},{"value":30,"theme":{"m":"loose"}}]}},
         "children":[
         {"type":"page","id":"p1","name":"One","children":[
         {"type":"frame","id":"card","reusable":true,"width":300,"height":100,"children":[
          {"type":"frame","id":"body","slot":["ref"],"width":200,"height":80}]},
         \#(body)
         ]},
         {"type":"page","id":"p2","name":"Two","children":[
         {"type":"frame","id":"holder","width":200,"height":200,"children":[
          {"type":"variants","id":"set01","reusable":{"s":["a","b"]},"gap":"$gap","children":[
           {"type":"rectangle","id":"va","reusable":{"s":"a"},"width":40,"height":20},
           {"type":"rectangle","id":"vb","reusable":{"s":"b"},"width":50,"height":30}]}]}]}]}
        """#
        let seed = try PenParser.parse(Data(json.utf8))
        return if let peer {
            EditableDocument(from: seed, peerID: PeerID(rawValue: peer))
        } else {
            EditableDocument(from: seed)
        }
    }

    private static func bytes(_ doc: EditableDocument) throws -> String {
        try #require(String(data: PenParser.encodeForFile(doc.materialize()), encoding: .utf8))
    }

    private static let loose = ["m": "loose"]

    private static func planHolder(_ doc: EditableDocument) throws -> DeletionPlan {
        try EditPlanner.planDelete(
            nodeIDs: ["holder"], components: .detach, in: doc, layout: SlotScreenFixture.layout(of: doc), theme: loose
        )
    }

    private static func check(_ body: String, page: Bool = false, label: String) throws {
        let doc = try make(body)
        let before = try bytes(doc)
        let plan = page
            ? try EditPlanner.planDeletePage("p2", components: .detach, in: doc, layout: SlotScreenFixture.layout(of: doc), theme: loose)
            : try planHolder(doc)
        var inverses: [[EditOperation]] = []
        let peerA = try make(body, peer: "aaa")
        let peerB = try make(body, peer: "bbb")
        let planA = page
            ? try EditPlanner.planDeletePage("p2", components: .detach, in: peerA, layout: SlotScreenFixture.layout(of: peerA), theme: loose)
            : try planHolder(peerA)
        for op in plan.operations {
            try inverses.append(doc.prepareInverse(of: op))
            try doc.apply(op)
        }
        for op in planA.operations {
            #expect(try peerB.applyRemote(peerA.applyLocal(op)).isEmpty)
        }
        let after = try bytes(doc)
        #expect(!after.contains("set01"), "\(label): ref remains")
        #expect(try Self.bytes(peerA) == Self.bytes(peerB), "\(label): peer diverged")
        for step in inverses.reversed().flatMap(\.self) {
            try doc.apply(step)
        }
        #expect(try Self.bytes(doc) == before, "\(label): undo")
    }

    @Test("fill in fill")
    func nested() throws {
        try Self.check(#"""
        {"type":"ref","id":"host","ref":"card","descendants":{"body":{"children":[
          {"type":"ref","id":"mid","ref":"card","descendants":{"body":{"children":[
            {"type":"ref","id":"fi","ref":"set01","variant":{"s":"b"}}]}}}]}}}
        """#, label: "nested")
    }

    @Test("fill in a component's ref, node delete")
    func inComponent() throws {
        try Self.check(#"""
        {"type":"frame","id":"outer","reusable":true,"width":300,"height":100,"children":[
         {"type":"ref","id":"h","ref":"card","descendants":{"body":{"children":[
           {"type":"ref","id":"fi","ref":"set01","variant":{"s":"b"}}]}}}]},
        {"type":"ref","id":"u","ref":"outer"}
        """#, label: "inComponent")
    }

    @Test("connector into a fill instance, page delete")
    func connector() throws {
        try Self.check(#"""
        {"type":"ref","id":"host","ref":"card","descendants":{"body":{"children":[
          {"type":"ref","id":"fi","ref":"set01","variant":{"s":"b"}}]}}},
        {"type":"rectangle","id":"other","x":0,"y":500,"width":10,"height":10},
        {"type":"connector","id":"cn","source":{"nodeId":"other"},"target":{"nodeId":"host/fi"}}
        """#, page: true, label: "connector")
    }
}
