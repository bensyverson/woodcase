//
//  VariantNestedPlacementTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Measuring a set places the unpositioned variant instances inside it, which moves
/// whatever its layout puts after them. The positions expected are what Pen (`pen` CLI
/// 0.3.22) answers through `scripts/pen-resolved` when each set is declared before the
/// sets that place it; declared after, Pen measures with those instances unplaced, and
/// Woodcase answers the same in either order
/// (`project/2026-12-03-pen-variants.md`).
@MainActor struct VariantNestedPlacementTests {
    /// A set of a 10-wide variant `a` and a variant `b`, laid out in a row.
    private nonisolated static func leaf(_ id: String, gap: Int) -> String {
        #"{"type":"variants","id":"\#(id)","reusable":{"s":["a","b"]},"gap":\#(gap),"children":["#
            + #"{"type":"rectangle","id":"\#(id)a","reusable":{"s":"a"},"width":10,"height":10},"#
            + #"{"type":"rectangle","id":"\#(id)b","reusable":{"s":"b"},"width":10,"height":10}]}"#
    }

    /// A set whose variant `a` is a group holding an unpositioned instance of `inner`'s
    /// variant `b`, and whose variant `b` follows it.
    private nonisolated static func holder(_ id: String, of inner: String, width: Int) -> String {
        #"{"type":"variants","id":"\#(id)","reusable":{"s":["a","b"]},"gap":10,"children":["#
            + #"{"type":"group","id":"\#(id)a","reusable":{"s":"a"},"children":["#
            + #"{"type":"rectangle","id":"\#(id)r","x":0,"y":0,"width":10,"height":10},"#
            + #"{"type":"ref","id":"\#(id)n","ref":"\#(inner)","variant":{"s":"b"}}]},"#
            + #"{"type":"rectangle","id":"\#(id)b","reusable":{"s":"b"},"width":\#(width),"height":\#(width)}]}"#
    }

    private nonisolated static func instance(_ id: String, of set: String) -> String {
        #"{"type":"ref","id":"\#(id)","ref":"\#(set)","variant":{"s":"b"}}"#
    }

    private static func x(of ids: [String], in nodes: [String]) throws -> [Double] {
        let document = try VariantFixture.editable(nodes.joined(separator: ","))
        let settled = SettledTree(document: document, theme: [:])
        return try ids.map { id in
            try #require(settled.rects.first { $0.key.hasPrefix("\(id)/") }?.value.x)
        }
    }

    private static let deep = leaf("deep", gap: 200)
    private static let mid = holder("mid", of: "deep", width: 20)
    private static let top = holder("top", of: "mid", width: 30)

    @Test("Positions carry through a chain of sets, whatever order declares them", arguments: [[0, 1, 2], [2, 1, 0], [2, 0, 1]])
    func chain(order: [Int]) throws {
        let sets = [Self.deep, Self.mid, Self.top]
        let nodes = order.map { sets[$0] } + [Self.instance("inst1", of: "top"), Self.instance("inst2", of: "mid")]
        #expect(try Self.x(of: ["inst1", "inst2"], in: nodes) == [260, 230])
    }

    @Test("An instance asked first measures the chain under its set", arguments: [["inst1", "inst2"], ["inst2", "inst1"]])
    func askedInAnyOrder(order: [String]) throws {
        let instances = ["inst1": Self.instance("inst1", of: "top"), "inst2": Self.instance("inst2", of: "mid")]
        let nodes = order.compactMap { instances[$0] } + [Self.top, Self.mid, Self.deep]
        #expect(try Self.x(of: ["inst1", "inst2"], in: nodes) == [260, 230])
    }

    @Test("Sets that place each other are measured once each, the loop left undrawn")
    func loop() throws {
        let nodes = [
            Self.holder("seta", of: "setb", width: 30), Self.holder("setb", of: "seta", width: 20),
            Self.instance("inst1", of: "seta"), Self.instance("inst2", of: "setb"),
        ]
        // Each group holds its rectangle and an instance left as written.
        #expect(try Self.x(of: ["inst1", "inst2"], in: nodes).count == 2)
    }

    @Test("A long chain of sets places through every one, away from the main thread's stack")
    nonisolated func longChain() throws {
        let count = 150
        var sets = [Self.leaf("s0", gap: 10)]
        for index in 1 ... count {
            sets.append(Self.holder("s\(index)", of: "s\(index - 1)", width: 10))
        }
        let json = (sets.reversed() + [Self.instance("inst1", of: "s\(count)")]).joined(separator: ",")
        let document = try VariantProbe.parse(json)
        let registry = PenRefExpander.buildRegistry(from: document.allPageChildren)
        let loops = ComponentLoopIndex(registry: registry)
        let placement = VariantPlacement(tables: VariantPlacement.Tables())
        // Each level is 20 wider than the one it places.
        #expect(placement.component("s\(count)b", registry: registry, loops: loops)?.common.x == .literal(Double(20 + 20 * count)))
    }
}
