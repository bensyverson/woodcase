//
//  VariantLintTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// `variant-undeclared`, `variant-shadowed` and `variant-no-match`: what Pen reads
/// differently from what a file seems to say about its variants.
@MainActor
struct VariantLintTests {
    private static func findings(_ nodes: String) throws -> [LintFinding] {
        try DocumentLinter.findings(in: VariantFixture.editable(nodes))
            .filter { $0.check.rawValue.hasPrefix("variant-") }
    }

    private static func set(_ axes: String, _ variants: [(String, String)]) -> String {
        let children = variants.map { id, reusable in
            ##"{"type":"rectangle","id":"\##(id)","name":"\##(id)","reusable":\##(reusable),"width":5,"height":5,"fill":"#000000"}"##
        }
        return #"{"type":"variants","id":"set01","name":"Chip","reusable":\#(axes),"children":[\#(children.joined(separator: ","))]}"#
    }

    private static func instance(_ id: String, _ variant: String, ref: String = "set01") -> String {
        #",{"type":"ref","id":"\#(id)","name":"\#(id)","ref":"\#(ref)","variant":\#(variant),"x":0,"y":100}"#
    }

    private static let axes = #"{"size":["s","l"],"tone":["r","b"]}"#

    @Test("A value or axis the set does not declare, on a variant and on a ref")
    func undeclared() throws {
        let clean = Self.set(Self.axes, [("a", #"{"size":"s"}"#), ("b", #"{"size":"l","tone":"r"}"#), ("c", "true")])
            + Self.instance("i1", #"{"size":"l"}"#)
        #expect(try Self.findings(clean) == [])
        let nodes = Self.set(Self.axes, [("a", #"{"size":"s"}"#), ("b", #"{"size":"xl"}"#), ("c", #"{"shade":"d","size":"l"}"#)])
            + Self.instance("i1", #"{"size":"huge"}"#) + Self.instance("i2", #"{"foo":"x"}"#)
        let found = try Self.findings(nodes).filter { $0.check == .variantUndeclared }
        #expect(found.map(\.nodeID) == ["b", "c", "i1", "i2"])
        #expect(found.first?.message.contains("size=xl") == true)
        #expect(found.last?.message.contains("foo") == true)
    }

    @Test("A variant written outside a set, and a variant asked of something that is not one")
    func misplaced() throws {
        let nodes = ##"{"type":"rectangle","id":"loose","name":"loose","reusable":{"size":"s"},"width":5,"height":5,"fill":"#000000"}"##
            + Self.instance("i1", #"{"size":"s"}"#, ref: "loose")
        let found = try Self.findings(nodes)
        #expect(found.map(\.check) == [.variantUndeclared, .variantUndeclared])
        #expect(found.map(\.nodeID) == ["loose", "i1"])
    }

    @Test("A variant no selection draws, because earlier ones match everything it would")
    func shadowed() throws {
        let nodes = Self.set(Self.axes, [
            ("a", #"{"size":"s"}"#), ("dup", #"{"size":"s"}"#), ("narrow", #"{"size":"s","tone":"b"}"#),
            ("lr", #"{"size":"l","tone":"r"}"#), ("lb", #"{"size":"l","tone":"b"}"#), ("rest", "true"),
        ])
        let found = try Self.findings(nodes)
        #expect(found.map(\.check) == [.variantShadowed, .variantShadowed, .variantShadowed])
        #expect(found.map(\.nodeID) == ["dup", "narrow", "rest"])
        #expect(found.first?.message.contains("a") == true)
    }

    @Test("A ref no variant meets draws the first, and a set with none draws nothing")
    func noMatch() throws {
        let nodes = Self.set(Self.axes, [("a", #"{"size":"s","tone":"r"}"#), ("b", #"{"size":"l","tone":"r"}"#)])
            + Self.instance("i1", #"{"tone":"b"}"#) + Self.instance("i2", #"{"size":"l"}"#)
            + #",{"type":"variants","id":"empty","name":"Empty","reusable":{"s":["a"]},"children":[]}"#
            + Self.instance("i3", "{}", ref: "empty")
        let found = try Self.findings(nodes)
        #expect(found.map(\.check) == [.variantNoMatch, .variantNoMatch])
        #expect(found.map(\.nodeID) == ["i1", "i3"])
        #expect(found.first?.message.contains("tone=b") == true)
    }

    @Test("An alias asks through the set it ends at")
    func alias() throws {
        let nodes = Self.set(Self.axes, [("a", #"{"size":"s","tone":"r"}"#)])
            + #",{"type":"ref","id":"al","name":"al","ref":"set01","variant":{"size":"l"},"reusable":true,"x":0,"y":50}"#
            + Self.instance("i1", "{}", ref: "al")
        let found = try Self.findings(nodes)
        #expect(found.map(\.nodeID) == ["al"])
    }
}
