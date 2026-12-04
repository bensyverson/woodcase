//
//  VariantThemeDetachTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A themed detach end to end (codec, peers, inverse), the detaches a delete makes under a
/// theme, and the board sources a render draws one at a time (leaf `qtYfuo`).
@MainActor
@Suite("Themed detach and render sources")
struct VariantThemeDetachTests {
    private static let json = #"""
    {"version":"2.26","themes":{"m":["tight","loose"]},"variables":{"gap":{"type":"number","value":[
     {"value":10,"theme":{"m":"tight"}},{"value":30,"theme":{"m":"loose"}}]}},
     "children":[{"type":"page","id":"page","name":"Page 1","children":[
     {"type":"variants","id":"set01","reusable":{"s":["a","b"]},"gap":"$gap","children":[
      {"type":"rectangle","id":"va","reusable":{"s":"a"},"width":40,"height":20},
      {"type":"rectangle","id":"vb","reusable":{"s":"b"},"width":50,"height":30}]},
     {"type":"ref","id":"inst1","ref":"set01","variant":{"s":"b"}}]}]}
    """#

    /// The set on page 2, its instance on page 1: deleting page 2 strands the instance.
    private static let twoPages = #"""
    {"version":"2.26","themes":{"m":["tight","loose"]},"variables":{"gap":{"type":"number","value":[
     {"value":10,"theme":{"m":"tight"}},{"value":30,"theme":{"m":"loose"}}]}},
     "children":[
     {"type":"page","id":"p1","name":"One","children":[
      {"type":"ref","id":"inst1","ref":"set01","variant":{"s":"b"}}]},
     {"type":"page","id":"p2","name":"Two","children":[
      {"type":"variants","id":"set01","reusable":{"s":["a","b"]},"gap":"$gap","children":[
       {"type":"rectangle","id":"va","reusable":{"s":"a"},"width":40,"height":20},
       {"type":"rectangle","id":"vb","reusable":{"s":"b"},"width":50,"height":30}]}]}]}
    """#

    private static let loose = ["m": "loose"]

    private static func seed(_ text: String = json) throws -> PenDocument {
        try PenParser.parse(Data(text.utf8))
    }

    private static func bytes(_ document: EditableDocument) throws -> String {
        try #require(String(data: PenParser.encodeForFile(document.materialize()), encoding: .utf8))
    }

    private static func x(of plan: EditableDocument.PlannedDetach) -> Double? {
        plan.subtree.common.x?.literalValue
    }

    // MARK: - A themed detach

    @Test("A themed detach round-trips through the codec; one without a theme encodes no theme key")
    func codec() throws {
        let themed = EditOperation.detachRef(.init(refNodeID: "inst1", theme: Self.loose))
        let back = try JSONDecoder().decode(EditOperation.self, from: JSONEncoder().encode(themed))
        #expect(back == themed)
        let plain = EditOperation.detachRef(.init(refNodeID: "inst1"))
        let data = try JSONEncoder().encode(plain)
        #expect(try !#require(String(data: data, encoding: .utf8)).contains("theme"))
        #expect(try JSONDecoder().decode(EditOperation.self, from: data) == plain)
    }

    @Test("A peer applying the themed detach's CRDT operations holds the same bytes")
    func peerConverges() throws {
        let a = try EditableDocument(from: Self.seed(), peerID: PeerID(rawValue: "aaa"))
        let b = try EditableDocument(from: Self.seed(), peerID: PeerID(rawValue: "bbb"))
        let ops = try a.applyLocal(.detachRef(.init(refNodeID: "inst1", theme: Self.loose)))
        #expect(b.applyRemote(ops).isEmpty)
        #expect(try Self.bytes(a) == Self.bytes(b))
        #expect(a.materialize().allPageChildren.contains { $0.common.x?.literalValue == 70 })
    }

    @Test("Undo of a themed detach restores the ref")
    func inverseRestores() throws {
        let doc = try EditableDocument(from: Self.seed())
        let before = try Self.bytes(doc)
        let op = EditOperation.detachRef(.init(refNodeID: "inst1", theme: Self.loose))
        let inverse = try doc.prepareInverse(of: op)
        try doc.apply(op)
        for step in inverse {
            try doc.apply(step)
        }
        #expect(try Self.bytes(doc) == before)
    }

    // MARK: - Detaches a delete makes

    @Test("The detach a node delete makes places the copy under the default theme unless given one")
    func deleteNodePlacement() throws {
        let doc = try EditableDocument(from: Self.seed())
        let op = EditOperation.DeleteNode(nodeID: "set01", instances: .detach)
        #expect(try Self.x(of: #require(doc.detachPlans(deleting: op).first)) == 50)
        #expect(try Self.x(of: #require(doc.detachPlans(deleting: op, theme: Self.loose).first)) == 70)
    }

    @Test("The detach a page delete makes places the copy under the default theme unless given one")
    func deletePagePlacement() throws {
        let doc = try EditableDocument(from: Self.seed(Self.twoPages))
        let op = EditOperation.DeletePage(pageID: "p2", instances: .detach)
        #expect(try Self.x(of: #require(doc.detachPlans(deletingPage: op).first)) == 50)
        #expect(try Self.x(of: #require(doc.detachPlans(deletingPage: op, theme: Self.loose).first)) == 70)
    }

    private static func detaches(_ plan: DeletionPlan) -> [EditOperation.DetachRef] {
        plan.operations.compactMap {
            if case let .detachRef(op) = $0 {
                op
            } else {
                nil
            }
        }
    }

    @Test("A node delete planned under a theme writes detaches that carry it, and none without one")
    func plannedDeleteCarriesTheme() throws {
        let doc = try EditableDocument(from: Self.seed())
        let layout = SlotScreenFixture.layout(of: doc)
        let themed = try EditPlanner.planDelete(
            nodeIDs: ["set01"], components: .detach, in: doc, layout: layout, theme: Self.loose
        )
        #expect(Self.detaches(themed) == [EditOperation.DetachRef(refNodeID: "inst1", theme: Self.loose)])
        let plain = try EditPlanner.planDelete(nodeIDs: ["set01"], components: .detach, in: doc, layout: layout)
        #expect(Self.detaches(plain) == [EditOperation.DetachRef(refNodeID: "inst1")])
    }

    @Test("A page delete planned under a theme applies to the copy placed under that theme")
    func pageDeleteApplies() throws {
        let doc = try EditableDocument(from: Self.seed(Self.twoPages))
        let plan = try EditPlanner.planDeletePage(
            "p2", components: .detach, in: doc, layout: SlotScreenFixture.layout(of: doc), theme: Self.loose
        )
        try SlotScreenFixture.apply(plan.operations, to: doc)
        let xs = doc.materialize().allPageChildren.compactMap { $0.common.x?.literalValue }
        #expect(xs.contains(70))
        #expect(!xs.contains(50))
    }

    @Test("A bare page delete op, which carries no theme, places under the default theme")
    func bareDeletePageIsDefaultTheme() throws {
        let doc = try EditableDocument(from: Self.seed(Self.twoPages))
        try doc.apply(.deletePage(.init(pageID: "p2", instances: .detach)))
        #expect(doc.materialize().allPageChildren.contains { $0.common.x?.literalValue == 50 })
    }

    // MARK: - Imports

    @Test("Resolving imports into a document whose pages were emptied does not trap")
    func importsIntoEmptyPages() {
        var host = PenDocument(imports: ["V": "lib.pen"], children: [])
        host.pages = []
        let lib = PenDocument(children: [PenNode(
            id: "btn", common: PenNodeCommon(reusable: true),
            kind: .frame(PenNode.FrameData(width: .fixed(10), height: .fixed(10)))
        )])
        let resolved = PenImportResolver.resolve(host, libraries: ["lib.pen": lib])
        #expect(resolved.allPageChildren.map(\.id) == ["V:btn"])
    }

    // MARK: - Render sources, one at a time

    @Test("Combinations list the themes and expand each on request, after the document is gone")
    func combinationsAreLazy() throws {
        var editable: EditableDocument? = try EditableDocument(from: Self.seed())
        let combinations = try PenBoardSource.Combinations(of: #require(editable))
        let eager = try PenBoardSource.perCombination(of: #require(editable), pins: [:])
        editable = nil
        #expect(combinations.themes == eager.map(\.theme))
        // Independent of perCombination: the value holds the document as it was
        // materialized, its instance still a ref, and no expanded source.
        let held = Mirror(reflecting: combinations).children
        #expect(!held.contains { $0.value is PenBoardSource || $0.value is [PenBoardSource] })
        let document = try #require(held.first { $0.label == "document" }?.value as? PenDocument)
        let instance = try #require(PenLayoutEngine.node(id: "inst1", in: document.allPageChildren))
        guard case .ref = instance.kind else {
            Issue.record("the held document is already expanded")
            return
        }
        for (theme, source) in eager {
            #expect(combinations.source(under: theme) == source)
        }
        func x(under theme: [String: String]) -> Double? {
            PenLayoutEngine.node(id: "inst1/vb", in: combinations.source(under: theme).document.allPageChildren)?
                .common.x?.literalValue
        }
        #expect(x(under: ["m": "tight"]) == 50)
        #expect(x(under: Self.loose) == 70)
    }

    @Test("A pin narrows the combinations")
    func combinationsPinned() throws {
        let combinations = try PenBoardSource.Combinations(of: EditableDocument(from: Self.seed()), pins: Self.loose)
        #expect(combinations.themes == [Self.loose])
    }
}
