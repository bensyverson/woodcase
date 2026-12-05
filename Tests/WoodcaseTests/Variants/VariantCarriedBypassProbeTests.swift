//
//  VariantCarriedBypassProbeTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Red probes from the review of da4b8a0: `origin: .carried` is a field any caller sets,
/// and it judges only the subtree's root, so a value typed fresh deeper passes.
@MainActor
struct VariantCarriedBypassProbeTests {
    private static let nodes = #"""
    {"type":"variants","id":"set01","name":"Chip","reusable":{"s":["a","b"]},"gap":10,"children":[
     {"type":"rectangle","id":"va","name":"A","reusable":{"s":"a"},"width":40,"height":20},
     {"type":"rectangle","id":"vb","name":"B","reusable":{"s":"b"},"width":50,"height":30}]},
    {"type":"frame","id":"board","name":"Board","width":300,"height":300,"layout":"vertical"}
    """#

    private static func frame(holding child: String) throws -> PenNode {
        try VariantProbe.parse(#"{"type":"frame","id":"fresh","width":50,"height":50,"children":[\#(child)]}"#)
            .pages[0].children[0]
    }

    private func refused(_ child: String) throws -> Bool {
        let document = try VariantFixture.editable(Self.nodes)
        let node = try Self.frame(holding: child)
        do {
            try document.apply(.insertNode(.init(node: node, parentID: "board", pageID: nil, origin: .carried)))
            return false
        } catch is EditingError {
            return true
        }
    }

    @Test("A fresh axis value under a carried root is still judged")
    func nestedValues() throws {
        #expect(try refused(#"{"type":"rectangle","id":"n1","reusable":{"s":"typed"},"width":5,"height":5}"#))
    }

    @Test("A fresh ref to an undeclared value under a carried root is still judged")
    func nestedRef() throws {
        #expect(try refused(#"{"type":"ref","id":"n2","ref":"set01","variant":{"s":"typed"}}"#))
    }

    @Test("A fresh set with a bad variant under a carried root is still judged")
    func nestedSet() throws {
        #expect(try refused(#"{"type":"variants","id":"n3","reusable":{"s":["a"]},"children":[{"type":"rectangle","id":"n4","reusable":{"s":"typed"},"width":5,"height":5}]}"#))
    }

    @Test("A carried set whose variants agree with its own axes passes")
    func nestedValidSet() throws {
        #expect(try !refused(#"{"type":"variants","id":"n5","reusable":{"s":["a"]},"children":[{"type":"rectangle","id":"n6","reusable":{"s":"a"},"width":5,"height":5}]}"#))
    }

    @Test("A carried ref to a declared value passes")
    func nestedValidRef() throws {
        #expect(try !refused(#"{"type":"ref","id":"n7","ref":"set01","variant":{"s":"a"}}"#))
    }

    @Test("A note made reusable below a carried root is judged")
    func nestedReusableNote() throws {
        #expect(try refused(#"{"type":"note","id":"n8","reusable":true,"content":"x"}"#))
    }
}
