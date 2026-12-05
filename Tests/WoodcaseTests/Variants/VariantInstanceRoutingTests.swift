//
//  VariantInstanceRoutingTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// An instance root's own `kind.` keys, `ref` and `variant`, as an inspector writes them:
/// stored on the `ref` node, never routed as a root override (issue `lSIJGC`).
@MainActor
struct VariantInstanceRoutingTests {
    private static let nodes = VariantFixture.set + #"""
    ,{"type":"ref","id":"inst1","name":"Inst","ref":"set01"}
    """#

    @Test("An inspection of an instance root stores its ref and variant on the ref node")
    func storageIsTheNode() throws {
        let document = try VariantFixture.editable(Self.nodes)
        let inspection = try #require(document.inspect(.node(id: "inst1")))
        #expect(inspection.storage(of: "kind.variant") == .node)
        #expect(inspection.storage(of: "kind.ref") == .node)
        #expect(inspection.storage(of: "kind.fills") == .instanceOverride)
    }

    @Test("The routed planner plans an instance's variant on the ref node, as a plain set does")
    func routedVariantIsASet() throws {
        let document = try VariantFixture.editable(Self.nodes)
        let intent = EditIntent.set(["kind.variant": .dictionary(["s": .string("b")])])
        let routed = try EditPlanner.plan(intent, routedAt: .node(id: "inst1"), in: document)
        #expect(try routed == EditPlanner.plan(intent, at: .node(id: "inst1"), in: document))
        #expect(routed.storage == .node)
        for operation in routed.operations {
            try document.apply(operation)
        }
        guard case let .ref(data)? = document.node(id: "inst1")?.kind else {
            Issue.record("inst1 is no ref")
            return
        }
        #expect(data.variant == ["s": "b"])
        #expect(data.rootOverrides == nil)
    }

    @Test("A routed set of the variant beside a root override splits between the ref node and the overrides")
    func routedVariantBesideAnOverride() throws {
        let document = try VariantFixture.editable(Self.nodes)
        let plan = try EditPlanner.plan(
            .set(["kind.variant": .dictionary(["s": .string("b")]), "kind.width": 90]),
            routedAt: .node(id: "inst1"), in: document
        )
        #expect(plan.operations.count == 2)
        #expect(plan.storage == .instanceOverride)
    }

    @Test("A root override of variant is refused naming kind.variant, the path that writes it")
    func reservedVariantNamesItsPath() {
        let reason = RootOverrideRefusal.refusing("variant")
        #expect(reason == .refStructure)
        #expect(reason?.propertyPath(for: "variant") == "kind.variant")
    }
}
