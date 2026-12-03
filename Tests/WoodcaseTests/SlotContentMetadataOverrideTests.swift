//
//  SlotContentMetadataOverrideTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// An override of a Woodcase-owned key on content an instance wrote into its own slot is
/// written into that node: its other metadata stays, and an unset removes the key.
@MainActor
struct SlotContentMetadataOverrideTests {
    private static let host = ##"""
    {"type":"frame","id":"Cmp03","name":"Host","reusable":true,"width":100,"height":100,
     "children":[{"type":"frame","id":"Slt01","name":"Hole","slot":[],"width":50,"height":50}]}
    """##

    private func document(content: String) throws -> EditableDocument {
        let ref = #"{"type":"ref","id":"Ref03","name":"Filled","ref":"Cmp03","descendants":{"Slt01":{"children":[\#(content)]}}}"#
        let file = #"{"version":"2.26","children":[{"type":"page","id":"page","name":"Page 1","children":[\#(Self.host),\#(ref)]}]}"#
        return try EditableDocument(from: PenParser.parse(Data(file.utf8)))
    }

    private func override(
        _ props: [String: AnyCodable] = [:], unset: [String] = [], in document: EditableDocument
    ) throws {
        let target = try #require(NodeAddress("Filled/Hole/Content"))
        let plan = try BatchApplier.plan(
            .override(BatchOperation.OverrideOp(target: target, props: props, unset: unset)), in: document, tags: [:]
        )
        for operation in plan.operations {
            try document.apply(operation)
        }
    }

    private func content(in document: EditableDocument) throws -> PenNode {
        let root = try document.expandRef(nodeID: "Ref03").expandedNode
        return try #require(root.kind.inlineChildren.first?.kind.inlineChildren.first)
    }

    private nonisolated static let blended = ##"""
    {"type":"rectangle","id":"Fil01","name":"Content","width":10,"height":10,"stroke":"#000000","strokeWidth":1,
     "metadata":{"type":"woodcase","woodcase":{"blendMode":"multiply"},"mine":"kept"}}
    """##

    @Test("An override of one metadata key keeps the content's others, and unsetting it removes only that one")
    func keepsOtherKeys() throws {
        let document = try document(content: Self.blended)
        try override(["kind.strokeDash": [1, 4]], in: document)
        var node = try content(in: document)
        #expect(node.strokeDash?.lengths == [1, 4])
        #expect(node.common.metadata?[woodcase: .blendMode] == "multiply")
        #expect(node.common.metadata?.extensions["mine"] == "kept")

        try override(unset: ["kind.strokeDash"], in: document)
        node = try content(in: document)
        #expect(node.strokeDash == nil)
        #expect(node.common.metadata?[woodcase: .blendMode] == "multiply")

        try override(unset: ["kind.blendMode"], in: document)
        node = try content(in: document)
        #expect(node.common.metadata?[woodcase: .blendMode] == nil)
        #expect(node.common.metadata?.extensions["mine"] == "kept")
    }

    @Test("A null removes the dash of content that writes it natively, and a bad value is refused")
    func nullNative() throws {
        let document = try document(content: ##"""
        {"type":"rectangle","id":"Fil01","name":"Content","width":10,"height":10,"stroke":"#000000","strokeWidth":1,"strokeDash":[2,2]}
        """##)
        #expect(throws: (any Error).self) { try override(["strokeDash": "wavy"], in: document) }
        try override(["strokeDash": .null], in: document)
        #expect(try content(in: document).strokeDash == nil)
        let text = try PenParser.encodeToString(document.materialize())
        #expect(!text.contains("strokeDash"), "\(text)")
    }
}
