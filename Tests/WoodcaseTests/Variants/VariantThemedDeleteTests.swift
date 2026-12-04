//
//  VariantThemedDeleteTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Where the copies a themed delete makes land: every instance the delete strands is
/// detached by an explicit themed op ahead of the delete, so the apply-time detach (which
/// carries no theme) finds nothing left to place.
@MainActor
@Suite("Themed delete placement")
struct VariantThemedDeleteTests {
    private static let twoPages = #"""
    {"version":"2.26","themes":{"m":["tight","loose"]},"variables":{"gap":{"type":"number","value":[
     {"value":10,"theme":{"m":"tight"}},{"value":30,"theme":{"m":"loose"}}]}},
     "children":[
     {"type":"page","id":"p1","name":"One","children":[
      {"type":"ref","id":"inst1","ref":"set01","variant":{"s":"b"}}]},
     {"type":"page","id":"p2","name":"Two","children":[
      {"type":"frame","id":"holder","width":200,"height":200,"children":[
      {"type":"variants","id":"set01","reusable":{"s":["a","b"]},"gap":"$gap","children":[
       {"type":"rectangle","id":"va","reusable":{"s":"a"},"width":40,"height":20},
       {"type":"rectangle","id":"vb","reusable":{"s":"b"},"width":50,"height":30}]}]}]}]}
    """#
    private static let loose = ["m": "loose"]

    private static func replica(_ peer: String? = nil) throws -> EditableDocument {
        let seed = try PenParser.parse(Data(twoPages.utf8))
        return if let peer {
            EditableDocument(from: seed, peerID: PeerID(rawValue: peer))
        } else {
            EditableDocument(from: seed)
        }
    }

    private static func bytes(_ doc: EditableDocument) throws -> String {
        try #require(String(data: PenParser.encodeForFile(doc.materialize()), encoding: .utf8))
    }

    private static func xs(_ doc: EditableDocument) -> [Double] {
        doc.materialize().allPageChildren.compactMap { $0.common.x?.literalValue }
    }

    enum Delete: CaseIterable {
        case page, frame

        @MainActor
        func plan(in doc: EditableDocument) throws -> DeletionPlan {
            let layout = SlotScreenFixture.layout(of: doc)
            return switch self {
            case .page:
                try EditPlanner.planDeletePage(
                    "p2", components: .detach, in: doc, layout: layout, theme: VariantThemedDeleteTests.loose
                )
            case .frame:
                try EditPlanner.planDelete(
                    nodeIDs: ["holder"], components: .detach, in: doc, layout: layout,
                    theme: VariantThemedDeleteTests.loose
                )
            }
        }
    }

    @Test("A delete planned under a theme places the stranded copy under that theme", arguments: Delete.allCases)
    func placement(_ delete: Delete) throws {
        let doc = try Self.replica()
        let plan = try delete.plan(in: doc)
        try SlotScreenFixture.apply(plan.operations, to: doc)
        #expect(Self.xs(doc).contains(70))
        #expect(!Self.xs(doc).contains(50))
    }

    @Test("Every stranded instance is detached by an explicit themed op ahead of the delete", arguments: Delete.allCases)
    func explicitDetaches(_ delete: Delete) throws {
        let plan = try delete.plan(in: Self.replica())
        let expected = EditOperation.detachRef(.init(refNodeID: "inst1", theme: Self.loose))
        let index = try #require(plan.operations.firstIndex(of: expected))
        let deleteIndex = try #require(plan.operations.firstIndex {
            switch $0 {
            case .deleteNode, .deletePage: true
            default: false
            }
        })
        #expect(index < deleteIndex)
    }

    @Test("Undo of a themed delete restores the document's bytes", arguments: Delete.allCases)
    func undoRestores(_ delete: Delete) throws {
        let doc = try Self.replica()
        let before = try Self.bytes(doc)
        let plan = try delete.plan(in: doc)
        var inverses: [[EditOperation]] = []
        for op in plan.operations {
            try inverses.append(doc.prepareInverse(of: op))
            try doc.apply(op)
        }
        for inverse in inverses.reversed() {
            for step in inverse {
                try doc.apply(step)
            }
        }
        #expect(try Self.bytes(doc) == before)
    }

    @Test("A peer replaying a themed delete holds the same bytes", arguments: Delete.allCases)
    func peerConverges(_ delete: Delete) throws {
        let a = try Self.replica("aaa")
        let b = try Self.replica("bbb")
        for op in try delete.plan(in: a).operations {
            #expect(try b.applyRemote(a.applyLocal(op)).isEmpty)
        }
        #expect(try Self.bytes(a) == Self.bytes(b))
        #expect(Self.xs(b).contains(70))
    }
}
