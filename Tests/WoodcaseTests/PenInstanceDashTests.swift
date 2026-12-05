//
//  PenInstanceDashTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A `strokeDash` a file writes on a `ref` or in its overrides is format 2.26's own, which
/// Pen keeps and draws; it strips an override's metadata (pen CLI 0.3.22, headless,
/// 2026-12-02). Woodcase holds an instance's dash in metadata, as every dash, and writes it
/// in the native key.
@MainActor
struct PenInstanceDashTests {
    private static let component = #"""
    {"type":"frame","id":"Cmp01","name":"Card","reusable":true,"width":100,"height":100,"stroke":"#000000","strokeWidth":2,
     "children":[{"type":"rectangle","id":"Rec01","name":"Box","width":50,"height":50,"stroke":"#000000","strokeWidth":2}]},
    {"type":"rectangle","id":"Oth01","name":"Other","x":400,"width":10,"height":10}
    """#

    private nonisolated static let nativeRef = #"""
    {"type":"ref","id":"Ref01","name":"Inst","ref":"Cmp01","x":200,"strokeDash":[6,3],"descendants":{"Rec01":{"strokeDash":[2,2]}}}
    """#

    private func file(_ nodes: String...) -> Data {
        Data(#"{"version":"2.26","children":[{"type":"page","id":"page","name":"Page 1","children":[\#(nodes.joined(separator: ","))]}]}"#.utf8)
    }

    private func editable(_ nodes: String...) throws -> EditableDocument {
        try EditableDocument(from: PenParser.parse(file(nodes.joined(separator: ","))))
    }

    private func json(_ data: Data) throws -> AnyCodable {
        try JSONDecoder().decode(AnyCodable.self, from: data)
    }

    private func written(_ document: EditableDocument) throws -> AnyCodable {
        try json(PenParser.encode(document.materialize()))
    }

    private func ref(_ id: String = "Ref01", in document: EditableDocument) throws -> (node: PenNode, data: PenNode.RefData) {
        let node = try #require(document.nodes[id])
        guard case let .ref(data) = node.kind else { throw CocoaError(.coderReadCorrupt) }
        return (node, data)
    }

    /// The dash the instance draws on its root and on the rectangle inside it.
    private func drawn(_ id: String = "Ref01", in document: EditableDocument) throws -> [[Double]?] {
        let root = try document.expandRef(nodeID: id).expandedNode
        let inner = try #require(root.kind.inlineChildren.first)
        return [root.strokeDash?.lengths, inner.strokeDash?.lengths]
    }

    /// Plans and applies an override, returning what undoes it, last step first.
    @discardableResult
    private func override(
        _ address: String, _ props: [String: AnyCodable] = [:], unset: [String] = [], in document: EditableDocument
    ) throws -> [EditOperation] {
        let plan = try BatchApplier.plan(
            .override(BatchOperation.OverrideOp(target: #require(NodeAddress(address)), props: props, unset: unset)),
            in: document, tags: [:]
        )
        var inverses: [EditOperation] = []
        for operation in plan.operations {
            let forward = operation.normalized(in: document)
            try inverses.insert(contentsOf: document.prepareInverse(of: forward), at: 0)
            try document.apply(forward)
        }
        return inverses
    }

    /// The dashes the file writes on the ref: its root's and the rectangle's, natively.
    private func spelled(_ id: String = "Ref01", in document: EditableDocument) throws -> [AnyCodable?] {
        let node = try #require(document.materialize().spellingStrokeDashes().pages[0].children.first { $0.id == id })
        guard case let .ref(data) = node.kind else { throw CocoaError(.coderReadCorrupt) }
        #expect(node.common.metadata?[woodcase: .strokeDash] == nil)
        return [data.rootOverrides?["strokeDash"], data.descendants?["Rec01"]?.properties["strokeDash"]]
    }

    private nonisolated static let bothRef = #"""
    {"type":"ref","id":"Ref01","name":"Inst","ref":"Cmp01","strokeDash":[6,3],
     "metadata":{"type":"woodcase","woodcase":{"strokeDash":[8,8]}},
     "descendants":{"Rec01":{"strokeDash":[2,2],"metadata":{"type":"woodcase","woodcase":{"strokeDash":[8,8]}}}}}
    """#

    private static let dash: AnyCodable = .array([.int(1), .int(4)])

    @Test("A ref's native strokeDash and its overrides' come back as written")
    func roundTrips() throws {
        let source = file(Self.component, Self.nativeRef)
        #expect(try json(PenParser.encode(PenParser.parse(source))) == json(source))
        let document = try EditableDocument(from: PenParser.parse(source))
        #expect(try written(document) == json(source))
        #expect(try drawn(in: document) == [[6, 3], [2, 2]])
    }

    @Test("Setting a dash on an instance writes it natively, and undo restores what was there")
    func setNative() throws {
        let document = try editable(Self.component, Self.nativeRef)
        let before = try written(document)
        var inverses = try override("Inst", ["strokeDash": Self.dash], in: document)
        inverses = try override("Inst/Box", ["kind.strokeDash": Self.dash], in: document) + inverses
        #expect(try spelled(in: document) == [Self.dash, Self.dash])
        #expect(try drawn(in: document) == [[1, 4], [1, 4]])
        for inverse in inverses {
            try document.apply(inverse)
        }
        #expect(try written(document) == before)
    }

    @Test("Unsetting a native dash removes it, shows the component's, and undo restores it", arguments: [
        nativeRef, bothRef,
    ])
    func unsetNative(instance: String) throws {
        let document = try editable(Self.component, instance)
        let before = try written(document)
        var inverses = try override("Inst", unset: ["kind.strokeDash"], in: document)
        inverses = try override("Inst/Box", unset: ["strokeDash"], in: document) + inverses
        #expect(try spelled(in: document) == [nil, nil])
        #expect(try drawn(in: document) == [nil, nil])
        for inverse in inverses {
            try document.apply(inverse)
        }
        #expect(try written(document) == before)
    }

    @Test("A null dash on a native instance clears the root's key and draws a descendant solid")
    func nullNative() throws {
        let document = try editable(Self.component, Self.nativeRef)
        try override("Inst", ["strokeDash": .null], in: document)
        try override("Inst/Box", ["strokeDash": .null], in: document)
        #expect(try spelled(in: document) == [nil, .array([])])
    }

    @Test("A bad native dash is refused")
    func badNative() throws {
        let document = try editable(Self.component, Self.nativeRef)
        let before = try written(document)
        #expect(throws: (any Error).self) { try override("Inst", ["strokeDash": .string("wavy")], in: document) }
        #expect(throws: (any Error).self) { try override("Inst/Box", ["strokeDash": .string("wavy")], in: document) }
        #expect(try written(document) == before)
    }

    @Test("Detaching an instance writes its native dashes natively")
    func detach() throws {
        let document = try editable(Self.component, Self.nativeRef)
        try document.apply(.detachRef(EditOperation.DetachRef(refNodeID: "Ref01")))
        let text = try PenParser.encodeToString(document.materialize())
        #expect(text.contains(#""strokeDash":[6,3]"#), "\(text)")
        #expect(text.contains(#""strokeDash":[2,2]"#), "\(text)")
        #expect(!text.contains("woodcase"), "\(text)")
    }

    private static let nativeComponent = component
        .replacingOccurrences(of: #""strokeWidth":2,\#n "children""#, with: #""strokeWidth":2,"strokeDash":[9,9],\#n "children""#)
        .replacingOccurrences(of: #""height":50,"#, with: #""height":50,"strokeDash":[7,7],"#)

    private static let plainRef = #"{"type":"ref","id":"Ref01","name":"Inst","ref":"Cmp01","x":200}"#

    @Test("An instance's override of a component's native dash is what it draws, and what a detach writes")
    func overridesNativeComponent() throws {
        let document = try editable(Self.nativeComponent, Self.plainRef)
        #expect(try drawn(in: document) == [[9, 9], [7, 7]])
        try override("Inst", ["strokeDash": Self.dash], in: document)
        try override("Inst/Box", ["strokeDash": Self.dash], in: document)
        #expect(try drawn(in: document) == [[1, 4], [1, 4]])
        try document.apply(.detachRef(EditOperation.DetachRef(refNodeID: "Ref01")))
        let copy = try #require(document.materialize().pages[0].children.last)
        #expect([copy.strokeDash?.lengths, copy.kind.inlineChildren.first?.strokeDash?.lengths] == [[1, 4], [1, 4]])
        let text = try PenParser.encodeToString(PenDocument(children: [copy]))
        #expect(!text.contains("woodcase"), "\(text)")
    }

    @Test("A ref holding a native dash and a metadata one draws the native, as Pen does, and keeps the other aside")
    func bothOnOneRef() throws {
        let document = try editable(Self.component, Self.bothRef)
        #expect(try drawn(in: document) == [[6, 3], [2, 2]])
        let shadow: AnyCodable = .array([.int(8), .int(8)])
        #expect(try ref(in: document).node.common.metadata?[woodcase: .shadowedStrokeDash] == shadow)
        let before = try written(document)
        var inverses = try override("Inst", ["strokeDash": Self.dash], in: document)
        inverses = try override("Inst/Box", ["strokeDash": Self.dash], in: document) + inverses
        #expect(try spelled(in: document) == [Self.dash, Self.dash])
        #expect(try ref(in: document).node.common.metadata?[woodcase: .shadowedStrokeDash] == shadow)
        for inverse in inverses {
            try document.apply(inverse)
        }
        #expect(try written(document) == before)
    }

    @Test("An outer instance's metadata dash wins over the native one an inner instance writes")
    func outerOverInner() throws {
        let alias = #"""
        {"type":"ref","id":"Ali01","name":"Alias","ref":"Cmp01","reusable":true,"strokeDash":[6,3],
         "descendants":{"Rec01":{"strokeDash":[2,2]}}}
        """#
        let outer = #"""
        {"type":"ref","id":"Ref01","name":"Inst","ref":"Ali01",
         "metadata":{"type":"woodcase","woodcase":{"strokeDash":[1,4]}},
         "descendants":{"Rec01":{"metadata":{"type":"woodcase","woodcase":{"strokeDash":[1,4]}}}}}
        """#
        let wrapper = #"""
        {"type":"frame","id":"Wrp01","name":"Wrap","reusable":true,"children":[
          {"type":"ref","id":"Nst01","name":"Nested","ref":"Cmp01","descendants":{"Rec01":{"strokeDash":[2,2]}}}]}
        """#
        let nested = #"""
        {"type":"ref","id":"Ref02","name":"Deep","ref":"Wrp01",
         "descendants":{"Nst01/Rec01":{"metadata":{"type":"woodcase","woodcase":{"strokeDash":[1,4]}}}}}
        """#
        let document = try editable(Self.component, alias, outer, wrapper, nested)
        #expect(try drawn(in: document) == [[1, 4], [1, 4]])
        let deep = try document.expandRef(nodeID: "Ref02").expandedNode
        #expect(deep.kind.inlineChildren.first?.kind.inlineChildren.first?.strokeDash?.lengths == [1, 4])
    }
}
