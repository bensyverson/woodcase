//
//  VariantPropertyWriteTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A property written on a variants set leaves it a variants set: the payload it shares
/// with a frame does not say which of the two it is.
@MainActor
struct VariantPropertyWriteTests {
    private static let set = #"{"type":"variants","id":"set01","reusable":{"s":["a"]},"children":[{"type":"frame","id":"va","reusable":true}]}"#

    @Test(
        "One write, or several at once, keeps the type",
        arguments: [["kind.gap": 4], ["kind.gap": 4, "kind.width": 90]] as [[String: Int]]
    )
    func keepsType(writes: [String: Int]) throws {
        let editable = try EditableDocument(from: VariantProbe.parse(Self.set))
        try editable.apply(.setProperties(EditOperation.SetProperties(
            nodeID: "set01", properties: writes.mapValues { .int($0) }
        )))
        #expect(editable.nodes["set01"]?.kind.typeName == "variants")
    }

    @Test("A journaled operation holding a set's payload reads back as a set's")
    func journaled() throws {
        let kind = try #require(VariantProbe.parse(Self.set).firstPageChildren.first).kind
        let operation = EditOperation.updateKind(EditOperation.UpdateKind(nodeID: "set01", kind: kind))
        let read = try JSONDecoder().decode(EditOperation.self, from: JSONEncoder().encode(operation))
        guard case let .updateKind(update) = read else {
            Issue.record("expected updateKind")
            return
        }
        #expect(update.kind.typeName == "variants")
    }

    @Test("A single field written through the codec keeps the type")
    func codec() throws {
        let node = try #require(VariantProbe.parse(Self.set).firstPageChildren.first)
        #expect(try NodePropertyCodec.setting(.int(4), at: "kind.gap", on: node).isVariantSet)
    }
}
