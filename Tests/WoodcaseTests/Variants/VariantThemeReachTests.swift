//
//  VariantThemeReachTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// The theme a document is read in reaches the paths that place an instance of a
/// variants set: detach and the board source `shot` and `render` draw (leaf `qtYfuo`).
@MainActor
@Suite("Variant placement under a theme")
struct VariantThemeReachTests {
    /// A set whose gap is `$gap` (10 under `tight`, 30 under `loose`): the second variant's
    /// instance lands 40 + gap along.
    private static let themed = #"""
    {"version":"2.26","themes":{"m":["tight","loose"]},"variables":{"gap":{"type":"number","value":[
     {"value":10,"theme":{"m":"tight"}},{"value":30,"theme":{"m":"loose"}}]}},
     "children":[{"type":"page","id":"page","name":"Page 1","children":[
     {"type":"variants","id":"set01","reusable":{"s":["a","b"]},"gap":"$gap","children":[
      {"type":"rectangle","id":"va","reusable":{"s":"a"},"width":40,"height":20},
      {"type":"rectangle","id":"vb","reusable":{"s":"b"},"width":50,"height":30}]},
     {"type":"ref","id":"inst1","ref":"set01","variant":{"s":"b"}}]}]}
    """#

    private static let loose = ["m": "loose"]

    private static func editable() throws -> EditableDocument {
        try EditableDocument(from: PenParser.parse(Data(themed.utf8)))
    }

    private static func x(of id: String, in document: PenDocument) -> Double? {
        PenLayoutEngine.node(id: id, in: document.allPageChildren)?.common.x?.literalValue
    }

    // MARK: - Detach

    @Test("A detach places the copy under the default theme unless given one")
    func detachDefaultTheme() throws {
        let editable = try Self.editable()
        let result = try editable.detachRef(EditOperation.DetachRef(refNodeID: "inst1"))
        #expect(Self.x(of: result.rootNodeID, in: editable.materialize()) == 50)
    }

    @Test("A detach places the copy under the theme it carries")
    func detachThemed() throws {
        let editable = try Self.editable()
        let op = EditOperation.DetachRef(refNodeID: "inst1", theme: Self.loose)
        let result = try editable.detachRef(op)
        #expect(Self.x(of: result.rootNodeID, in: editable.materialize()) == 70)
    }

    @Test("A detach applied as an operation honors its theme")
    func detachThemedApplied() throws {
        let editable = try Self.editable()
        try editable.apply(.detachRef(EditOperation.DetachRef(refNodeID: "inst1", theme: Self.loose)))
        #expect(editable.materialize().allPageChildren.contains { $0.common.x?.literalValue == 70 })
    }

    // MARK: - Board source

    @Test("A board source expands under the theme it is given")
    func boardSourceThemed() throws {
        let editable = try Self.editable()
        let plain = PenBoardSource(editable)
        let themed = PenBoardSource(editable, theme: Self.loose)
        #expect(Self.x(of: "inst1/vb", in: plain.document) == 50)
        #expect(Self.x(of: "inst1/vb", in: themed.document) == 70)
    }

    @Test("A source per theme combination expands each under its own theme")
    func sourcePerCombination() throws {
        let editable = try Self.editable()
        let sources = PenBoardSource.perCombination(of: editable, pins: [:])
        let byMode = Dictionary(uniqueKeysWithValues: sources.map { ($0.theme["m"] ?? "", $0.source) })
        #expect(sources.count == 2)
        #expect(byMode["tight"].flatMap { Self.x(of: "inst1/vb", in: $0.document) } == 50)
        #expect(byMode["loose"].flatMap { Self.x(of: "inst1/vb", in: $0.document) } == 70)
    }

    @Test("A pinned axis yields one source, expanded under the pin")
    func sourcePinned() throws {
        let editable = try Self.editable()
        let sources = PenBoardSource.perCombination(of: editable, pins: Self.loose)
        #expect(sources.count == 1)
        #expect(sources.first.flatMap { Self.x(of: "inst1/vb", in: $0.source.document) } == 70)
    }
}
