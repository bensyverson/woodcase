//
//  VariantRoleSurvivalTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A variants set is a role on a frame payload, which a copy of the payload alone can
/// drop. These authoring paths keep it, through undo, redo, copy and the written file.
@MainActor
struct VariantRoleSurvivalTests {
    private static let set = #"""
    {"type":"variants","id":"set01","name":"Chip","reusable":{"size":["s","l"]},"children":[
     {"type":"frame","id":"va","name":"A","reusable":{"size":"s"},"width":40,"height":20}]}
    """#

    /// A document whose set was written by an author, as `add` writes it.
    private static func editable() throws -> EditableDocument {
        let editable = try VariantFixture.editable(
            #"{"type":"frame","id":"board","name":"Board","width":500,"height":500,"layout":"none","children":[]}"#
        )
        try editable.apply(.insertNode(.init(node: authored(set), parentID: nil, pageID: nil)))
        return editable
    }

    private static func authored(_ json: String) throws -> PenNode {
        let decoder = JSONDecoder()
        decoder.userInfo[PenDecodingMode.userInfoKey] = PenDecodingMode.authoring
        return try decoder.decode(PenNode.self, from: Data(json.utf8))
    }

    /// The set as it stands, in the store and in the written file.
    private static func expectSet(_ editable: EditableDocument, _ label: String, id: String = "set01") throws {
        #expect(editable.nodes[id]?.kind.typeName == "variants", "\(label): store")
        let written = try PenParser.parse(PenParser.encodeCanonical(editable.materialize()))
        var pending = written.allPageChildren
        var found: PenNode?
        while let node = pending.popLast() {
            if node.id == id {
                found = node
            }
            pending += node.kind.inlineChildren
        }
        #expect(found?.isVariantSet == true, "\(label): file")
        guard case .variantAxes? = found?.common.reusable else {
            Issue.record("\(label): axes")
            return
        }
    }

    /// Applies an operation and returns what takes it back, in the order to apply it.
    private static func applyWithInverse(_ operation: EditOperation, to editable: EditableDocument) throws -> [EditOperation] {
        let inverse = try editable.prepareInverse(of: operation)
        try editable.apply(operation)
        return inverse
    }

    private static func applying(_ operation: EditOperation, to editable: EditableDocument, _ label: String) throws {
        let inverse = try applyWithInverse(operation, to: editable)
        try expectSet(editable, label)
        for undo in inverse {
            try editable.apply(undo)
        }
        try expectSet(editable, "undo of \(label)")
        try editable.apply(operation)
        try expectSet(editable, "redo of \(label)")
    }

    @Test("Writes of the set's axes and layout")
    func writes() throws {
        let editable = try Self.editable()
        try Self.applying(.setProperties(.init(nodeID: "set01", properties: [
            "common.reusable": .dictionary(["size": .array([.string("s"), .string("l"), .string("xl")])]),
        ])), to: editable, "axes")
        try Self.applying(.setProperties(.init(nodeID: "set01", properties: ["kind.gap": .int(3)])), to: editable, "gap")
    }

    @Test("A move, and a delete undone and redone")
    func moveAndDelete() throws {
        let editable = try Self.editable()
        try Self.applying(.moveNode(.init(nodeID: "set01", newParentID: "board", index: 0, pageID: nil)), to: editable, "move")
        let delete = EditOperation.deleteNode(.init(nodeID: "set01"))
        for undo in try Self.applyWithInverse(delete, to: editable) {
            try editable.apply(undo)
        }
        try Self.expectSet(editable, "undo of delete")
        try editable.apply(delete)
        #expect(editable.nodes["set01"] == nil)
    }

    @Test("A replacement of the set's subtree")
    func replace() throws {
        let editable = try Self.editable()
        let subtree = try editable.materializeSubtree(rootID: "set01")
        var changed = subtree
        changed.common.name = "Chips"
        try Self.applying(.replaceSubtree(.init(node: changed)), to: editable, "replace")
    }

    @Test("The set inserted by an authored subtree survives undo and redo")
    func insert() throws {
        let editable = try Self.editable()
        let node = try PenNode(
            id: "s2",
            common: PenNodeCommon(name: "Two", reusable: .variantAxes(["a": ["1"]])),
            kind: #require(editable.nodes["set01"]).kind
        )
        let insert = EditOperation.insertNode(.init(node: node, parentID: nil, pageID: nil))
        let inverse = try Self.applyWithInverse(insert, to: editable)
        try Self.expectSet(editable, "insert", id: "s2")
        for undo in inverse {
            try editable.apply(undo)
        }
        try editable.apply(insert)
        try Self.expectSet(editable, "redo of insert", id: "s2")
    }

    @Test("A journaled and decoded undo of a delete keeps it")
    func journaled() throws {
        let editable = try Self.editable()
        for undo in try Self.applyWithInverse(.deleteNode(.init(nodeID: "set01")), to: editable) {
            try editable.apply(JSONDecoder().decode(EditOperation.self, from: JSONEncoder().encode(undo)))
        }
        try Self.expectSet(editable, "journaled undo")
    }
}
