//
//  VariantCacheTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// An editing store whose caches are warm answers after an edit inside a set as one
/// freshly loaded does.
@MainActor
struct VariantCacheTests {
    private static let instances = VariantFixture.set
        + #",{"type":"ref","id":"inst1","ref":"set01","variant":{"s":"b"},"descendants":{"ka":{"width":9}}}"#
        + #",{"type":"ref","id":"inst2","ref":"vb","descendants":{"ka":{"width":7}}}"#
        + #",{"type":"ref","id":"inst3","ref":"set01"}"#
        + #",{"type":"frame","id":"card1","reusable":true,"width":100,"height":100,"children":["#
        + #"{"type":"ref","id":"nest1","ref":"set01","variant":{"s":"b"}}]}"#
        + #",{"type":"ref","id":"outer","ref":"card1","descendants":{"nest1/ka":{"width":11}}}"#

    private static func expectFresh(_ document: EditableDocument, after label: String) throws {
        let fresh = EditableDocument(from: document.materialize())
        #expect(document.expanded(for: .canvas) == fresh.expanded(for: .canvas), "expanded after \(label)")
        for id in ["inst1", "inst2", "inst3", "outer"] where document.nodes[id] != nil {
            let warm = try? document.expandRef(nodeID: id).expandedNode
            let cold = try? fresh.expandRef(nodeID: id).expandedNode
            #expect(warm == cold, "\(id) after \(label)")
            #expect(document.revision(of: id) == fresh.revision(of: id), "revision of \(id) after \(label)")
        }
        let warm = try TreeView.rows(of: document, expandInstances: true, properties: ["kind.width"])
        let cold = try TreeView.rows(of: fresh, expandInstances: true, properties: ["kind.width"])
        #expect(warm.map(\.id) == cold.map(\.id), "rows after \(label)")
        #expect(warm.map(\.properties) == cold.map(\.properties), "row values after \(label)")
        #expect(warm.map(\.rect) == cold.map(\.rect), "row rects after \(label)")
    }

    @Test("A component moved into a set moves its instances' revisions as a fresh load reads them")
    func componentJoiningASet() throws {
        let document = try VariantFixture.editable(
            VariantFixture.set + #",{"type":"rectangle","id":"comp1","reusable":true},{"type":"ref","id":"ci","ref":"comp1"}"#
        )
        func expectFreshRevision(_ label: String) {
            let fresh = EditableDocument(from: document.materialize())
            #expect(document.revision(of: "ci") == fresh.revision(of: "ci"), "\(label)")
            #expect(document.documentRevision == fresh.documentRevision, "\(label)")
        }
        _ = document.documentRevision
        try document.apply(.moveNode(.init(nodeID: "comp1", newParentID: "set01", pageID: nil)))
        expectFreshRevision("joining")
        try document.apply(.moveNode(.init(nodeID: "comp1", newParentID: nil, pageID: nil)))
        expectFreshRevision("leaving")
    }

    @Test("Edits inside a set, its variants and their nodes")
    func editsInsideASet() throws {
        let document = try VariantFixture.editable(Self.instances)
        func apply(_ label: String, _ operation: EditOperation) throws {
            try document.apply(operation)
            try Self.expectFresh(document, after: label)
        }
        func set(_ id: String, _ path: String, _ value: AnyCodable) -> EditOperation {
            .setProperties(.init(nodeID: id, properties: [path: value]))
        }
        try Self.expectFresh(document, after: "load")
        try apply("rename the drawn node", set("kb", "common.name", .string("Z")))
        try apply("rename it back", set("kb", "common.name", .string("K")))
        try apply("rename the carried-from node", set("ka", "common.name", .string("Q")))
        try apply("rename it back too", set("ka", "common.name", .string("K")))
        try apply("reorder variants", .moveNode(.init(nodeID: "vb", newParentID: "set01", index: 0, pageID: nil)))
        try apply("reorder values", set("set01", "common.reusable", .dictionary(["s": .array([.string("b"), .string("a")])])))
        try apply("change a variant's values", set("va", "common.reusable", .dictionary(["s": .string("b")])))
        try apply("write the set's gap", set("set01", "kind.gap", .int(3)))
        #expect(document.nodes["set01"]?.kind.typeName == "variants")
        let extra = PenNode(id: "extra", common: PenNodeCommon(name: "K"), kind: .rectangle(.init()))
        try apply("insert a same-named node", .insertNode(.init(node: extra, parentID: "vb", pageID: nil)))
        try apply("delete it", .deleteNode(.init(nodeID: "extra")))
    }

    @Test("A sibling's edit moves the revision of a direct ref to a variant")
    func directRefIsPinnedByTheSet() throws {
        let document = try VariantFixture.editable(Self.instances)
        let before = document.revision(of: "inst2")
        try document.apply(.setProperties(.init(nodeID: "ka", properties: ["common.name": .string("Q")])))
        #expect(document.revision(of: "inst2") != before)
        #expect(document.revisionCoverage(of: "inst2").contains("ka"))
    }

    @Test("A component retyped into a set, and back, redraws its instances")
    func retype() throws {
        let nodes = VariantFixture.plainFrame.replacingOccurrences(of: #""name":"Chip","#, with: #""name":"Chip","reusable":true,"#)
            + #",{"type":"ref","id":"inst1","ref":"set01"}"#
        let document = try VariantFixture.editable(nodes)
        try Self.expectFresh(document, after: "load")
        for role in [PenNode.FrameData.Role.variants, .frame] {
            guard case let .frame(data) = try #require(document.nodes["set01"]).kind else { return }
            try document.apply(.updateKind(.init(nodeID: "set01", kind: .frame(data.inRole(role)))))
            try Self.expectFresh(document, after: "retype to \(role)")
        }
    }
}
