//
//  VariantClipboardTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A clip of an instance of a set brings the set as it brings any component.
@MainActor
struct VariantClipboardTests {
    private static let board = #"{"type":"frame","id":"board","width":10,"height":10}"#

    private static func paste(_ id: String, from source: EditableDocument, into target: EditableDocument) throws {
        let clip = try PenClip.extract(nodeIDs: [id], from: source)
        for operation in try clip.plan(into: target, at: .inPlace).operations {
            try target.apply(operation)
        }
    }

    private static func sets(in document: EditableDocument) -> Int {
        document.nodes.values.count { $0.isVariantSet }
    }

    @Test("Pasting an instance back into its document reuses the set", arguments: ["set01", "vb"])
    func sameDocument(ref: String) throws {
        let document = try VariantFixture.editable(VariantFixture.set + #",{"type":"ref","id":"inst1","ref":"\#(ref)","x":200}"#)
        try Self.paste("inst1", from: document, into: document)
        #expect(Self.sets(in: document) == 1)
        #expect(document.nodes.count == 7)
    }

    @Test("Pasting a direct ref to a variant elsewhere brings its whole set")
    func variantRef() throws {
        let source = try VariantFixture.editable(VariantFixture.set + #",{"type":"ref","id":"inst1","ref":"vb","x":200}"#)
        let target = try VariantFixture.editable(Self.board)
        try Self.paste("inst1", from: source, into: target)
        #expect(Self.sets(in: target) == 1)
        let drawn = try #require(target.expanded(for: .canvas).firstPageChildren.first { $0.id.contains("/") })
        guard case let .frame(frame) = drawn.kind else {
            Issue.record("expected a frame, got \(drawn.kind.typeName)")
            return
        }
        #expect(frame.width == .fixed(80))
    }

    @Test("Pasting an instance of a set elsewhere twice brings the set once")
    func twice() throws {
        let source = try VariantFixture.editable(VariantFixture.set + #",{"type":"ref","id":"inst1","ref":"set01","x":200}"#)
        let target = try VariantFixture.editable(Self.board)
        try Self.paste("inst1", from: source, into: target)
        try Self.paste("inst1", from: source, into: target)
        #expect(Self.sets(in: target) == 1)
    }
}
