//
//  VariantThemedFillDeleteTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Where a copy lands when the instance it replaces is written inside a slot fill: a
/// delete carries no theme, so a planner given one detaches the fill's instance itself,
/// ahead of the delete, with an override laid out under that theme.
@MainActor
@Suite("Themed delete of a slot-fill instance")
struct VariantThemedFillDeleteTests {
    private static let json = #"""
    {"version":"2.26","themes":{"m":["tight","loose"]},"variables":{"gap":{"type":"number","value":[
     {"value":10,"theme":{"m":"tight"}},{"value":30,"theme":{"m":"loose"}}]}},
     "children":[
     {"type":"page","id":"p1","name":"One","children":[
     {"type":"frame","id":"card","reusable":true,"width":300,"height":100,"children":[
      {"type":"frame","id":"body","slot":["ref"],"width":200,"height":80}]},
     {"type":"ref","id":"host","ref":"card","descendants":{"body":{"children":[
      {"type":"ref","id":"fi","ref":"set01","variant":{"s":"b"}}]}}},
     ]},
     {"type":"page","id":"p2","name":"Two","children":[
     {"type":"frame","id":"holder","width":200,"height":200,"children":[
      {"type":"variants","id":"set01","reusable":{"s":["a","b"]},"gap":"$gap","children":[
       {"type":"rectangle","id":"va","reusable":{"s":"a"},"width":40,"height":20},
       {"type":"rectangle","id":"vb","reusable":{"s":"b"},"width":50,"height":30}]}]}]}]}
    """#
    private static let loose = ["m": "loose"]

    private static func replica(_ peer: String? = nil) throws -> EditableDocument {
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

    /// The `x` of the node the fill now holds.
    private static func filledX(_ doc: EditableDocument) -> Double? {
        guard case let .ref(data)? = doc.nodes["host"]?.kind,
              case let .array(children)? = data.descendants?["body"]?.properties["children"],
              case let .dictionary(first)? = children.first,
              let x = first["x"]
        else { return nil }
        return switch x {
        case let .double(value): value
        case let .int(value): Double(value)
        default: nil
        }
    }

    private static func plan(in doc: EditableDocument) throws -> DeletionPlan {
        try EditPlanner.planDelete(
            nodeIDs: ["holder"], components: .detach, in: doc, layout: SlotScreenFixture.layout(of: doc), theme: loose
        )
    }

    @Test("A delete planned under a theme places a fill's copy under that theme")
    func placement() throws {
        let doc = try Self.replica()
        try SlotScreenFixture.apply(Self.plan(in: doc).operations, to: doc)
        #expect(Self.filledX(doc) == 70)
    }

    @Test("The fill is detached by an override ahead of the delete")
    func explicitOverride() throws {
        let plan = try Self.plan(in: Self.replica())
        let index = try #require(plan.operations.firstIndex {
            if case let .overrideDescendant(op) = $0 {
                op.refNodeID == "host"
            } else {
                false
            }
        })
        let deleteIndex = try #require(plan.operations.firstIndex {
            if case .deleteNode = $0 {
                true
            } else {
                false
            }
        })
        #expect(index < deleteIndex)
    }

    @Test("Undo restores the bytes")
    func undoRestores() throws {
        let doc = try Self.replica()
        let before = try Self.bytes(doc)
        var inverses: [[EditOperation]] = []
        for op in try Self.plan(in: doc).operations {
            try inverses.append(doc.prepareInverse(of: op))
            try doc.apply(op)
        }
        for step in inverses.reversed().flatMap(\.self) {
            try doc.apply(step)
        }
        #expect(try Self.bytes(doc) == before)
    }

    @Test("A peer replaying the plan holds the same bytes")
    func peerConverges() throws {
        let a = try Self.replica("aaa")
        let b = try Self.replica("bbb")
        for op in try Self.plan(in: a).operations {
            #expect(try b.applyRemote(a.applyLocal(op)).isEmpty)
        }
        #expect(try Self.bytes(a) == Self.bytes(b))
        #expect(Self.filledX(b) == 70)
    }

    @Test("A page delete holding the set places the fill's copy under the theme")
    func pageDelete() throws {
        let doc = try Self.replica()
        let plan = try EditPlanner.planDeletePage(
            "p2", components: .detach, in: doc, layout: SlotScreenFixture.layout(of: doc), theme: Self.loose
        )
        try SlotScreenFixture.apply(plan.operations, to: doc)
        #expect(Self.filledX(doc) == 70)
    }
}
