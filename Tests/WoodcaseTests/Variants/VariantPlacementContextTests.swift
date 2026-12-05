//
//  VariantPlacementContextTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// An instance of a variant is placed from its set as drawn in place: under the ancestors
/// the set sits in, and under the theme the caller reads the document in (leaves
/// `MQu2CX` and `qtYfuo`).
@MainActor
@Suite("Variant placement in context")
struct VariantPlacementContextTests {
    /// A set whose gap is `$gap` (10 under `tight`, 30 under `loose`), so the instance of
    /// its second variant lands 40 + gap along.
    private static let themed = #"""
    {"type":"variants","id":"set01","reusable":{"s":["a","b"]},"gap":"$gap","children":[
     {"type":"rectangle","id":"va","reusable":{"s":"a"},"width":40,"height":20},
     {"type":"rectangle","id":"vb","reusable":{"s":"b"},"width":50,"height":30}]},
    {"type":"ref","id":"inst1","ref":"set01","variant":{"s":"b"}}
    """#

    /// The same set filling a 400-wide frame and packed to the end, with its instance
    /// outside the frame: the variant lands at the frame's width less 50.
    private static let packed = #"""
    {"type":"frame","id":"p","width":400,"height":100,"layout":"vertical","children":[
     {"type":"variants","id":"set01","reusable":{"s":["a","b"]},"gap":10,"width":"fill_container","justifyContent":"end","children":[
      {"type":"rectangle","id":"va","reusable":{"s":"a"},"width":40,"height":20},
      {"type":"rectangle","id":"vb","reusable":{"s":"b"},"width":50,"height":30}]}]},
    {"type":"ref","id":"inst1","ref":"set01","variant":{"s":"b"}}
    """#

    private static func editable(_ nodes: String) throws -> EditableDocument {
        let json = #"{"version":"2.26","themes":{"m":["tight","loose"]},"variables":{"gap":{"type":"number","value":["#
            + #"{"value":10,"theme":{"m":"tight"}},{"value":30,"theme":{"m":"loose"}}]}},"#
            + #""children":[{"type":"page","id":"page","name":"Page 1","children":[\#(nodes)]}]}"#
        return try EditableDocument(from: PenParser.parse(Data(json.utf8)))
    }

    private static let loose = ["m": "loose"]

    private static func x(of node: PenNode) -> Double? {
        node.common.x?.literalValue
    }

    // MARK: - Ancestors

    @Test("A change to an ancestor's size re-places the instance")
    func ancestorResizeReplaces() throws {
        let editable = try Self.editable(Self.packed)
        #expect(try Self.x(of: editable.expandRef(nodeID: "inst1").expandedNode) == 350)
        try editable.apply(.setProperties(.init(nodeID: "p", properties: ["kind.width": 500])))
        #expect(try Self.x(of: editable.expandRef(nodeID: "inst1").expandedNode) == 450)
    }

    @Test("A change to an ancestor of a set moves the revision of its instances")
    func ancestorResizeMovesRevision() throws {
        let editable = try Self.editable(Self.packed)
        let before = try #require(editable.revision(of: "inst1"))
        try editable.apply(.setProperties(.init(nodeID: "p", properties: ["kind.width": 500])))
        #expect(editable.revision(of: "inst1") != before)
    }

    @Test("A change to an unrelated root leaves the instance's revision and expansion")
    func unrelatedEditKeepsRevision() throws {
        let editable = try Self.editable(Self.packed + #",{"type":"rectangle","id":"far","width":5,"height":5}"#)
        let before = try #require(editable.revision(of: "inst1"))
        try editable.apply(.setProperties(.init(nodeID: "far", properties: ["kind.width": 9])))
        #expect(editable.revision(of: "inst1") == before)
    }

    // MARK: - Theme in effect (qtYfuo)

    @Test("expandRef places under the theme it is given")
    func expandRefTheme() throws {
        let editable = try Self.editable(Self.themed)
        #expect(try Self.x(of: editable.expandRef(nodeID: "inst1").expandedNode) == 50)
        #expect(try Self.x(of: editable.expandRef(nodeID: "inst1", theme: Self.loose).expandedNode) == 70)
        #expect(try Self.x(of: editable.expandRef(nodeID: "inst1").expandedNode) == 50)
    }

    @Test("expandSubtree places under the theme it is given")
    func expandSubtreeTheme() throws {
        let editable = try Self.editable(Self.themed)
        let (node, _) = try editable.expandSubtree(rootID: "inst1", theme: Self.loose)
        #expect(Self.x(of: node) == 70)
    }

    @Test("rootRects places under the theme it is given")
    func rootRectsTheme() throws {
        let editable = try Self.editable(Self.themed)
        #expect(editable.rootRects(onPage: nil)["inst1"]?.x == 50)
        #expect(editable.rootRects(onPage: nil, theme: Self.loose)["inst1"]?.x == 70)
    }

    @Test("expandedDocument places under the theme it is given")
    func expandedDocumentTheme() throws {
        let editable = try Self.editable(Self.themed)
        let (document, _) = editable.expandedDocument(theme: Self.loose)
        let drawn = try #require(document.pages[0].children.first { $0.id.hasPrefix("inst1") })
        #expect(Self.x(of: drawn) == 70)
    }

    // MARK: - Order

    /// A set inside a frame of its own: `deep` a leaf, `mid` placing it, `top` placing
    /// that, the chain `VariantNestedPlacementTests` measures at the top level.
    private static func framed(_ id: String, gap: Int, inner: String?, width: Int) -> String {
        let first = if let inner {
            #"{"type":"group","id":"\#(id)a","reusable":{"s":"a"},"children":["#
                + #"{"type":"rectangle","id":"\#(id)r","x":0,"y":0,"width":10,"height":10},"#
                + #"{"type":"ref","id":"\#(id)n","ref":"\#(inner)","variant":{"s":"b"}}]}"#
        } else {
            #"{"type":"rectangle","id":"\#(id)a","reusable":{"s":"a"},"width":10,"height":10}"#
        }
        let set = #"{"type":"variants","id":"\#(id)","reusable":{"s":["a","b"]},"gap":\#(gap),"children":["#
            + first + #",{"type":"rectangle","id":"\#(id)b","reusable":{"s":"b"},"width":\#(width),"height":\#(width)}]}"#
        return #"{"type":"frame","id":"f_\#(id)","layout":"none","width":900,"height":100,"children":["# + set + "]}"
    }

    @Test("Sets in frames place through a chain whatever order declares them", arguments: [[0, 1, 2], [2, 1, 0], [2, 0, 1]])
    func framedChainOrder(order: [Int]) throws {
        let sets = [
            Self.framed("deep", gap: 200, inner: nil, width: 10),
            Self.framed("mid", gap: 10, inner: "deep", width: 20),
            Self.framed("top", gap: 10, inner: "mid", width: 30),
        ]
        let instances = [
            #"{"type":"ref","id":"inst1","ref":"top","variant":{"s":"b"}}"#,
            #"{"type":"ref","id":"inst2","ref":"mid","variant":{"s":"b"}}"#,
        ]
        let nodes = (order.map { sets[$0] } + instances).joined(separator: ",")
        let settled = try SettledTree(document: Self.editable(nodes), theme: [:])
        let xs = try ["inst1", "inst2"].map { id in
            try #require(settled.rects.first { $0.key.hasPrefix("\(id)/") }?.value.x)
        }
        #expect(xs == [260, 230])
    }
}
