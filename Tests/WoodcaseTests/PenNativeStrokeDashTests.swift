//
//  PenNativeStrokeDashTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A `strokeDash` written on the node itself is format 2.26's own, which Pen draws, so it
/// is written back there and never moved into metadata, which Pen does not draw.
@MainActor
struct PenNativeStrokeDashTests {
    private static let file = Data(##"""
    {"version":"2.26","children":[{"type":"page","id":"page","name":"Page 1","children":[
     {"type":"rectangle","id":"r","width":10,"height":10,"stroke":"#000000","strokeWidth":1,"strokeDash":[8,4]}]}]}
    """##.utf8)

    private func rectangle(in data: Data) throws -> [String: AnyCodable] {
        let root = try JSONDecoder().decode(AnyCodable.self, from: data)
        guard case let .dictionary(document) = root, case let .array(pages)? = document["children"],
              case let .dictionary(page)? = pages.first, case let .array(nodes)? = page["children"],
              case let .dictionary(node)? = nodes.first
        else { throw CocoaError(.coderReadCorrupt) }
        return node
    }

    @Test("Woodcase draws a native dash, and setting it writes it natively")
    func set() throws {
        let document = try EditableDocument(from: PenParser.parse(Self.file))
        #expect(document.nodes["r"]?.strokeDash == PenStrokeDash(lengths: [8, 4], phase: 0))
        try document.apply(.setProperties(EditOperation.SetProperties(
            nodeID: "r", properties: ["common.metadata": .dictionary([
                "type": .string("woodcase"), "woodcase": .dictionary(["strokeDash": .array([.int(2), .int(2)])]),
            ])]
        )))
        let written = try rectangle(in: PenParser.encodeCanonical(document.materialize()))
        #expect(written["strokeDash"] == .array([.int(2), .int(2)]))
        #expect(written["metadata"] == nil)
    }

    @Test("Removing a native dash writes none")
    func removed() throws {
        let document = try EditableDocument(from: PenParser.parse(Self.file))
        try document.apply(.setProperties(EditOperation.SetProperties(nodeID: "r", properties: ["common.metadata": .null])))
        let written = try rectangle(in: PenParser.encodeCanonical(document.materialize()))
        #expect(written["strokeDash"] == nil)
        #expect(written["metadata"] == nil)
    }
}
