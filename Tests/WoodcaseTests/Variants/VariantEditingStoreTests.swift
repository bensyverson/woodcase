//
//  VariantEditingStoreTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// The editing store reads instances of variant sets as the file pipeline draws them,
/// takes writes on them, and guards a set as it guards any component.
@MainActor
struct VariantEditingStoreTests {
    private static let nodes = #"""
    {"type":"variants","id":"set01","name":"Chip","reusable":{"s":["a","b"]},"children":[
     {"type":"frame","id":"va","reusable":{"s":"a"},"width":40,"height":20,"children":[
      {"type":"rectangle","id":"ka","name":"K","width":4,"height":4}]},
     {"type":"frame","id":"vb","reusable":{"s":"b"},"width":80,"height":30,"children":[
      {"type":"rectangle","id":"kb","name":"K","width":6,"height":6}]}]},
    {"type":"ref","id":"inst1","name":"Inst","ref":"set01","variant":{"s":"b"}},
    {"type":"ref","id":"inst2","name":"Direct","ref":"va"},
    {"type":"frame","id":"board","name":"Board","width":100,"height":100}
    """#

    private static func editable() throws -> EditableDocument {
        try EditableDocument(from: VariantProbe.parse(nodes))
    }

    private static func drawn(_ id: String, in editable: EditableDocument) throws -> PenNode {
        try #require(editable.expanded(for: .canvas).firstPageChildren.first { $0.id.hasPrefix("\(id)/") })
    }

    @Test("The store expands every probe as the file pipeline does", arguments: ["selection", "overrides", "paths", "carry"])
    func expandsAlike(probe: String) throws {
        let document = try VariantProbe.document("variants-\(probe)")
        let editable = EditableDocument(from: document)
        #expect(editable.expanded(for: .canvas) == PenRefExpander.expand(document, for: .canvas))
        for node in document.firstPageChildren where node.kind.nodeType == .ref {
            let expanded = try editable.expandRef(nodeID: node.id).expandedNode
            #expect(expanded == PenRefExpander.expand(document, for: .canvas).firstPageChildren.first {
                $0.id.hasPrefix("\(node.id)/")
            }, "\(node.id)")
        }
    }

    @Test("The expanded tree lists the nodes Pen does, each with a rect", arguments: ["selection", "overrides", "paths", "carry"])
    func treeRowsHaveRects(probe: String) throws {
        let editable = try EditableDocument(from: VariantProbe.document("variants-\(probe)"))
        let rows = try TreeView.rows(of: editable, expandInstances: true)
        #expect(try rows.count == VariantProbe.penRows("variants-\(probe)").count)
        #expect(rows.filter { $0.rect == nil }.map(\.id) == [])
    }

    @Test(
        "A tree row shows the override a switched variant takes",
        arguments: [("e01", "e01/lDot", "#00FFFF"), ("e04", "e04/lIn", "#00FFFF"), ("f04", "f04/cta/sDot", "#FFFF00"), ("f02", "f02/cta/sDot", "#00FF00")]
    )
    func treeShowsCarried(root: String, row: String, fill: String) throws {
        let editable = try EditableDocument(from: VariantProbe.document("variants-overrides"))
        let rows = try TreeView.rows(of: editable, root: root, expandInstances: true, properties: ["kind.fills"])
        let found = try #require(rows.first { $0.id == row }, "\(rows.map(\.id))")
        #expect(found.properties?["kind.fills"] == .string(fill))
    }

    @Test("A set's row is marked as a component")
    func treeMarksSet() throws {
        let rows = try TreeView.rows(of: Self.editable(), root: "set01")
        #expect(rows.map(\.type) == ["variants", "frame", "rectangle", "frame", "rectangle"])
        #expect(rows.map(\.isReusable) == [true, true, false, true, false])
    }

    @Test("An override written on an instance of a set draws on the variant it shows")
    func descendantOverride() throws {
        let editable = try Self.editable()
        try editable.apply(.overrideDescendant(EditOperation.OverrideDescendant(
            refNodeID: "inst1", descendantID: "kb", properties: ["width": .int(9)]
        )))
        try editable.apply(.overrideRoot(EditOperation.OverrideRoot(refNodeID: "inst1", properties: ["width": .int(120)])))
        let drawn = try Self.drawn("inst1", in: editable)
        guard case let .frame(frame) = drawn.kind, case let .rectangle(child)? = frame.children?.first?.kind else {
            Issue.record("expected a frame holding a rectangle")
            return
        }
        #expect(frame.width == .fixed(120))
        #expect(child.width == .fixed(9))
    }

    @Test("An instance of a set detaches into the variant it shows")
    func detach() throws {
        let editable = try Self.editable()
        try editable.apply(.detachRef(EditOperation.DetachRef(refNodeID: "inst1")))
        let node = try #require(editable.materialize().firstPageChildren.first { $0.common.name == "Inst" })
        #expect(node.kind.typeName == "frame")
        #expect(node.common.reusable == nil)
        #expect(node.kind.inlineChildren.first?.common.name == "K")
    }

    @Test("A set with instances, or a variant referenced directly, is not deleted out from under them")
    func deleteGuarded() throws {
        let editable = try Self.editable()
        #expect(throws: EditingError.self) {
            try editable.apply(.deleteNode(EditOperation.DeleteNode(nodeID: "set01")))
        }
        #expect(throws: EditingError.componentHasInstances(componentID: "va", instanceIDs: ["inst2"])) {
            try editable.apply(.deleteNode(EditOperation.DeleteNode(nodeID: "va")))
        }
    }

    @Test("Placing a set inside one of its variants would close a loop, and is refused")
    func loopRefused() throws {
        let editable = try Self.editable()
        #expect(editable.componentLoop(placingInstanceOf: "set01", under: "vb") != nil)
        #expect(editable.componentLoop(placingInstanceOf: "va", under: "vb") != nil)
        #expect(editable.componentLoop(placingInstanceOf: "set01", under: "board") == nil)
        let probe = PenNode(id: "again", common: PenNodeCommon(), kind: .ref(PenNode.RefData(ref: "va")))
        #expect(throws: EditingError.self) {
            try editable.apply(.insertNode(EditOperation.InsertNode(node: probe, parentID: "vb", pageID: nil)))
        }
    }

    @Test("Switching an instance's variant redraws it")
    func switching() throws {
        let editable = try Self.editable()
        #expect(try Self.drawn("inst1", in: editable).id == "inst1/vb")
        try editable.apply(.setProperties(EditOperation.SetProperties(
            nodeID: "inst1", properties: ["kind.variant": .dictionary(["s": .string("a")])]
        )))
        #expect(try Self.drawn("inst1", in: editable).id == "inst1/va")
    }

    @Test("Changing a variant's axis values redraws the instances")
    func reselects() throws {
        let editable = try Self.editable()
        #expect(try Self.drawn("inst2", in: editable).id == "inst2/va")
        _ = try editable.expandRef(nodeID: "inst1")
        var common = try #require(editable.nodes["va"]).common
        common.reusable = .variantValues(["s": "b"])
        try editable.apply(.updateCommon(EditOperation.UpdateCommon(nodeID: "va", common: common)))
        #expect(try editable.expandRef(nodeID: "inst1").expandedNode.id == "inst1/va")
    }
}
