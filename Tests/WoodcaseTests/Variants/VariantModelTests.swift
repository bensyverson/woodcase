//
//  VariantModelTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A `variants` node as a modeled container, and what counts as a component.
struct VariantModelTests {
    private static let set = #"""
    {"type":"variants","id":"set01","name":"Chip","gap":10,"fill":"#FFFFFF","zzz":1,
     "reusable":{"size":["s","l"]},"children":[
      {"type":"rectangle","id":"vS","reusable":{"size":"s"},"width":40,"height":20},
      {"type":"rectangle","id":"vL","reusable":true,"width":120,"height":40},
      {"type":"rectangle","id":"plain","width":5,"height":5}]}
    """#

    private func node() throws -> PenNode {
        try #require(VariantProbe.parse(Self.set).firstPageChildren.first)
    }

    @Test("A variants node is a frame in the variants role, children and all")
    func decodes() throws {
        let node = try node()
        guard case let .frame(data) = node.kind else {
            Issue.record("expected a frame payload")
            return
        }
        #expect(data.role == .variants)
        #expect(data.children?.map(\.id) == ["vS", "vL", "plain"])
        #expect(data.gap == .literal(10))
        #expect(node.kind.typeName == "variants")
        #expect(node.kind.nodeType == .variants)
        #expect(node.isVariantSet)
        #expect(node.extras.keys.contains("zzz"))
    }

    @Test("It is written back as it was read")
    func roundTrips() throws {
        let document = try VariantProbe.parse(Self.set)
        let written = try PenParser.encodeCanonical(EditableDocument(from: document).materialize())
        #expect(try PenParser.parse(written) == document)
        #expect(String(decoding: written, as: UTF8.self).contains(#/"type"\s*:\s*"variants"/#))
    }

    @Test("A patch keeps the role")
    func patched() throws {
        let patched = try PenNodePatcher.patched(node(), with: ["gap": .int(4)])
        #expect(patched.isVariantSet)
    }

    @Test("A frame is not a set")
    func frameRole() {
        #expect(PenNode.FrameData().role == .frame)
    }

    @Test("The set, its variants and their catch-alls are components; other children are not")
    func components() throws {
        let node = try node()
        let children = node.kind.inlineChildren
        #expect(node.isComponentDefinition)
        #expect(children.map(\.isComponentDefinition) == [true, true, false])
        let registry = try PenRefExpander.buildRegistry(from: VariantProbe.parse(Self.set).allPageChildren)
        #expect(registry.keys.sorted() == ["set01", "vL", "vS"])
    }

    @Test("Export expansion strips the set, as it does every definition")
    func exportStrips() throws {
        #expect(try PenRefExpander.expand(VariantProbe.parse(Self.set)).firstPageChildren.isEmpty)
        #expect(try PenRefExpander.expand(VariantProbe.parse(Self.set), for: .canvas).firstPageChildren.count == 1)
    }

    @Test("Authoring a set is refused until variant editing lands")
    func authoringRefused() {
        let decoder = JSONDecoder()
        decoder.userInfo[PenDecodingMode.userInfoKey] = PenDecodingMode.authoring
        #expect(throws: DecodingError.self) {
            _ = try decoder.decode(PenNode.self, from: Data(#"{"id":"a","type":"variants"}"#.utf8))
        }
    }
}
