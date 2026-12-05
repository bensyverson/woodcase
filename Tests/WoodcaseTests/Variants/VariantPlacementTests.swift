//
//  VariantPlacementTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// An instance that writes no `x` or `y` takes the position the variant it draws has
/// inside its set, in an editing store as in the file pipeline
/// (`variants-place.pen` is what Pen answers).
@MainActor
struct VariantPlacementTests {
    /// A flex set: `va` lays out at (12, 12) and `vb`, 10 apart, at (62, 12).
    private static let set = #"""
    {"type":"variants","id":"set01","name":"Chip","reusable":{"s":["a","b"]},"gap":"$gap","padding":12,"children":[
     {"type":"rectangle","id":"va","name":"A","reusable":{"s":"a"},"width":40,"height":20},
     {"type":"rectangle","id":"vb","name":"B","reusable":{"s":"b"},"width":50,"height":30}]}
    """#

    private static let instances = set + #",{"type":"ref","id":"inst1","name":"One","ref":"set01","variant":{"s":"b"}}"#
        + #",{"type":"ref","id":"inst2","name":"Two","ref":"set01","variant":{"s":"b"},"x":3,"y":4}"#

    private static func document() throws -> PenDocument {
        let json = #"{"version":"2.26","themes":{"m":["tight","loose"]},"variables":{"gap":{"type":"number","value":["#
            + #"{"value":10,"theme":{"m":"tight"}},{"value":30,"theme":{"m":"loose"}}]}},"#
            + #""children":[{"type":"page","id":"page","name":"Page 1","children":[\#(instances)]}]}"#
        return try PenParser.parse(Data(json.utf8))
    }

    private static func editable() throws -> EditableDocument {
        try EditableDocument(from: document())
    }

    private static func position(of node: PenNode) -> [Double] {
        [node.common.x?.literalValue ?? .nan, node.common.y?.literalValue ?? .nan]
    }

    private static func expandedPosition(_ id: String, in editable: EditableDocument) throws -> [Double] {
        try position(of: editable.expandRef(nodeID: id).expandedNode)
    }

    @Test("A cached expansion follows the set's layout, and a written position stays")
    func expandRefFollowsTheSet() throws {
        let editable = try Self.editable()
        #expect(try Self.expandedPosition("inst1", in: editable) == [62, 12])
        #expect(try Self.expandedPosition("inst2", in: editable) == [3, 4])
        try editable.apply(.setProperties(.init(nodeID: "va", properties: ["kind.width": .int(100)])))
        #expect(try Self.expandedPosition("inst1", in: editable) == [122, 12])
    }

    @Test("A cached expansion follows a variable the set's layout reads")
    func expandRefFollowsVariables() throws {
        let editable = try Self.editable()
        #expect(try Self.expandedPosition("inst1", in: editable) == [62, 12])
        try editable.apply(.updateVariable(.init(name: "gap", variable: PenVariable(type: .number, value: .simple(.int(1))))))
        #expect(try Self.expandedPosition("inst1", in: editable) == [53, 12])
    }

    @Test("A settled tree places the instance, under the theme it settles", arguments: [("tight", 62.0), ("loose", 82.0)])
    func settledUnderTheme(theme: String, x: Double) throws {
        let settled = try SettledTree(document: Self.editable(), theme: ["m": theme])
        let rect = try #require(settled.rects["inst1/vb"])
        #expect([rect.x, rect.y] == [x, 12])
    }

    @Test("A settle that reuses an earlier one places the instance again after the set changes")
    func reusedSettle() throws {
        let editable = try Self.editable()
        let sizes = TextSizeCache()
        let first = SettledTree(document: editable, theme: [:], textSizes: sizes, reusing: nil)
        #expect(first.rects["inst1/vb"]?.x == 62)
        try editable.apply(.setProperties(.init(nodeID: "va", properties: ["kind.width": .int(100)])))
        let second = SettledTree(document: editable, theme: [:], textSizes: sizes, reusing: first)
        #expect(second.rects["inst1/vb"]?.x == 122)
    }

    @Test("The root rects measured alone are the settled ones")
    func rootRects() throws {
        let rect = try #require(Self.editable().rootRects()["inst1"])
        #expect([rect.x, rect.y] == [62, 12])
    }

    @Test("A subtree expansion places the instance")
    func subtree() throws {
        let (node, _) = try Self.editable().expandSubtree(rootID: "inst1")
        #expect(Self.position(of: node) == [62, 12])
    }

    @Test("A detach writes the position the instance drew at")
    func detach() throws {
        let editable = try Self.editable()
        try editable.apply(.detachRef(.init(refNodeID: "inst1")))
        let node = try #require(editable.materialize().pages[0].children.first { $0.common.name == "One" })
        #expect(Self.position(of: node) == [62, 12])
    }

    @Test("Expanding the file places the instance as the store does")
    func filePipeline() throws {
        let expanded = try PenRefExpander.expand(Self.document())
        let node = try #require(expanded.pages[0].children.first { $0.id == "inst1/vb" })
        #expect(Self.position(of: node) == [62, 12])
    }

    @Test("A disabled variant, which its set does not lay out, leaves its instance at the origin, unlike its sibling's")
    func disabledVariant() throws {
        let nodes = #"{"type":"variants","id":"off","reusable":{"s":["a","b"]},"padding":12,"children":["#
            + #"{"type":"rectangle","id":"oa","reusable":{"s":"a"},"width":40,"height":20},"#
            + #"{"type":"rectangle","id":"ob","reusable":{"s":"b"},"enabled":false,"width":50,"height":30}]},"#
            + #"{"type":"ref","id":"o1","ref":"off","variant":{"s":"b"}},{"type":"ref","id":"o2","ref":"off"}"#
        let node = try VariantProbe.drawn("o1", in: nodes)
        #expect(node.common.x == nil && node.common.y == nil)
        #expect(try Self.position(of: VariantProbe.drawn("o2", in: nodes)) == [12, 12])
    }

    @Test("An instance writing layoutPosition absolute leaves its parent's flex, as Pen has it")
    func ownLayoutPosition() throws {
        let nodes = #"{"type":"rectangle","id":"c","reusable":true,"width":10,"height":10},"#
            + #"{"type":"frame","id":"p","width":100,"height":100,"children":["#
            + #"{"type":"ref","id":"r","ref":"c","layoutPosition":"absolute","x":3,"y":4}]}"#
        let frame = try VariantProbe.drawn("p", in: nodes)
        #expect(frame.kind.inlineChildren.first?.common.layoutPosition == .absolute)
    }
}
