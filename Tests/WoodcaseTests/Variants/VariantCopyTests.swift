//
//  VariantCopyTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// `cp` of a set or a variant places what pen CLI 0.3.22's `Copy` places.
@MainActor
struct VariantCopyTests {
    private static let nodes = VariantFixture.set + #",{"type":"frame","id":"board","width":300,"height":300,"layout":"vertical"}"#

    private static func copy(_ source: String, into parent: String) throws -> PenNode {
        let document = try VariantFixture.editable(nodes)
        let operations = try BatchOperation.decodeJSONL(#"{"op":"cp","source":"\#(source)","parent":"\#(parent)"}"#)
        let report = BatchApplier.apply(operations, to: document)
        let created = try #require(report.lines.first?.created.first, "\(report.lines)")
        return try #require(document.nodes[created.id])
    }

    @Test("A set copies as an instance of it")
    func set() throws {
        let node = try Self.copy("set01", into: "board")
        guard case let .ref(data) = node.kind else {
            Issue.record("expected a ref, got \(node.kind.typeName)")
            return
        }
        #expect(data.ref == "set01")
        #expect(data.variant == nil)
    }

    @Test("A variant copies as an instance of its set asking for its values")
    func variant() throws {
        let node = try Self.copy("vb", into: "board")
        guard case let .ref(data) = node.kind else {
            Issue.record("expected a ref, got \(node.kind.typeName)")
            return
        }
        #expect(data.ref == "set01")
        #expect(data.variant == ["s": "b"])
    }

    @Test("A variant copied into its own set is a new variant")
    func intoOwnSet() throws {
        let node = try Self.copy("vb", into: "set01")
        #expect(node.kind.typeName == "frame")
        #expect(node.common.reusable == .variantValues(["s": "b"]))
    }
}
