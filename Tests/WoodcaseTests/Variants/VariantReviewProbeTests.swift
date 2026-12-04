//
//  VariantReviewProbeTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Red probes for variant findings still to be fixed. The positions expected are what
/// Pen (`pen` CLI 0.3.22) answers through `scripts/pen-resolved`.
@MainActor
@Suite("Variant review probes")
struct VariantReviewProbeTests {
    private static let chip = #"""
    {"type":"variants","id":"set01","reusable":{"s":["a","b"]},"gap":10,"children":[
     {"type":"rectangle","id":"va","reusable":{"s":"a"},"width":40,"height":20},
     {"type":"rectangle","id":"vb","reusable":{"s":"b"},"width":50,"height":30}]}
    """#

    /// A component holding a `ref` that asks a value its set does not declare, as a
    /// file may, and an instance of it.
    private static let stale = chip + #",{"type":"frame","id":"card1","reusable":true,"layout":"none","width":90,"height":90,"children":["#
        + #"{"type":"ref","id":"old","ref":"set01","variant":{"s":"gone"}}]},{"type":"ref","id":"cardi","ref":"card1"}"#

    @Test("Detaching an instance carries a value the file already holds")
    func detachCarriesStaleValue() throws {
        let editable = try VariantFixture.editable(Self.stale)
        try editable.apply(.detachRef(.init(refNodeID: "cardi")))
    }

    @Test("Inserting a copy of a subtree carries a value the file already holds")
    func copyCarriesStaleValue() throws {
        let editable = try VariantFixture.editable(Self.stale)
        var copy = try editable.materializeSubtree(rootID: "card1")
        copy = PenRefExpander.prefixIDs(in: copy, prefix: "copy").withoutSlashes()
        try editable.apply(.insertNode(.init(node: copy, parentID: nil, pageID: nil, origin: .carried)))
    }

    @Test(
        "An instance lands where its set, drawn in place, puts the variant",
        arguments: [
            // An ancestor's theme sets the gap.
            (#"{"type":"frame","id":"p","width":400,"height":100,"layout":"none","theme":{"m":"loose"},"children":[SET]}"#, #""gap":"$gap""#, 70.0, 0.0),
            // The set fills its parent and packs its variants to the end.
            (#"{"type":"frame","id":"p","width":400,"height":100,"layout":"vertical","children":[SET]}"#, #""gap":10,"width":"fill_container","justifyContent":"end""#, 350.0, 0.0),
            // The set fills its parent's height and packs its variants to the bottom.
            (#"{"type":"frame","id":"p","width":400,"height":100,"layout":"horizontal","children":[SET]}"#, #""gap":10,"height":"fill_container","alignItems":"end""#, 50.0, 70.0),
        ]
    )
    func placedInContext(around: String, keys: String, x: Double, y: Double) throws {
        let first = #"{"type":"rectangle","id":"va","reusable":{"s":"a"},"width":40,"height":20}"#
        try Self.expectPlaced(first: first, around: around, keys: keys, at: [x, y])
    }

    @Test("An instance lands after a variant that is a group around a placed instance")
    func placedAfterNestedInstance() throws {
        let around = #"{"type":"variants","id":"inner","reusable":{"s":["a","b"]},"gap":100,"children":["#
            + #"{"type":"rectangle","id":"na","reusable":{"s":"a"},"width":40,"height":20},"#
            + #"{"type":"rectangle","id":"nb","reusable":{"s":"b"},"width":40,"height":20}]},SET"#
        let first = #"{"type":"group","id":"va","reusable":{"s":"a"},"children":["#
            + #"{"type":"rectangle","id":"r0","x":0,"y":0,"width":10,"height":10},"#
            + #"{"type":"ref","id":"nr","ref":"inner","variant":{"s":"b"}}]}"#
        try Self.expectPlaced(first: first, around: around, keys: #""gap":10"#, at: [190, 0])
    }

    /// Checks where an instance of `set01`'s variant `vb` lands, with `set01` written
    /// with `keys` and the variant `first` before `vb`, in place of `SET` in `around`.
    private static func expectPlaced(first: String, around: String, keys: String, at point: [Double]) throws {
        let set = #"{"type":"variants","id":"set01","reusable":{"s":["a","b"]},\#(keys),"children":[\#(first),"#
            + #"{"type":"rectangle","id":"vb","reusable":{"s":"b"},"width":50,"height":30}]}"#
        let nodes = around.replacingOccurrences(of: "SET", with: set)
            + #",{"type":"ref","id":"inst1","ref":"set01","variant":{"s":"b"}}"#
        let json = #"{"version":"2.26","themes":{"m":["tight","loose"]},"variables":{"gap":{"type":"number","value":["#
            + #"{"value":10,"theme":{"m":"tight"}},{"value":30,"theme":{"m":"loose"}}]}},"#
            + #""children":[{"type":"page","id":"page","name":"Page 1","children":[\#(nodes)]}]}"#
        let settled = try SettledTree(document: EditableDocument(from: PenParser.parse(Data(json.utf8))), theme: [:])
        let rect = try #require(settled.rects["inst1/vb"])
        #expect([rect.x, rect.y] == point)
    }

    @Test("A move does not leave axis values outside a set")
    func moveOutOfTheSet() throws {
        let editable = try VariantFixture.editable(Self.chip)
        #expect(throws: EditingError.self) {
            try editable.apply(.moveNode(.init(nodeID: "vb", newParentID: nil, index: 0, pageID: nil)))
        }
    }
}

private extension PenNode {
    /// The subtree with the slashes of its prefixed ids replaced, so it can be inserted.
    func withoutSlashes() -> PenNode {
        PenTreeRewrite.rewrite(self, context: ()) { current, _ in
            .descend(
                PenNode(
                    id: current.id.replacingOccurrences(of: "/", with: "_"),
                    common: current.common, kind: current.kind, extras: current.extras
                ),
                ()
            )
        } ?? self
    }
}
