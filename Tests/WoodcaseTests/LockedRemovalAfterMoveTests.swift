//
//  LockedRemovalAfterMoveTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// The lock rule judges a removal against where the edit's earlier moves have put each
/// node: no list of moves and deletes takes a locked node away.
@MainActor
struct LockedRemovalAfterMoveTests {
    private static let json = """
    {"version": "2.26", "children": [
      {"type": "page", "id": "pg1", "name": "one", "children": [
        {"id": "Ddd", "type": "frame", "children": [{"id": "Xxx", "type": "frame", "children": [
          {"id": "Lok", "type": "rectangle", "metadata": {"type": "woodcase", "woodcase": {"locked": true}}}]}]},
        {"id": "Eee", "type": "frame", "children": [{"id": "Inn", "type": "frame"}]},
        {"id": "Fff", "type": "frame"}]},
      {"type": "page", "id": "pg2", "name": "two", "children": [{"id": "Ggg", "type": "frame"}]}]}
    """

    private nonisolated static func move(_ node: String, to parent: String?, page: String? = nil) -> EditOperation {
        .moveNode(.init(nodeID: node, newParentID: parent, pageID: page))
    }

    private nonisolated static func delete(_ node: String) -> EditOperation {
        .deleteNode(.init(nodeID: node))
    }

    private func document() throws -> EditableDocument {
        try EditableDocument(from: PenParser.parse(Data(Self.json.utf8)))
    }

    @Test("A locked node moved into something the edit then deletes is refused", arguments: [
        [move("Xxx", to: "Eee"), delete("Eee")],
        [move("Xxx", to: "Eee"), delete("Eee"), delete("Ddd")],
        [move("Xxx", to: "Eee"), delete("Ddd"), delete("Eee")],
        [move("Xxx", to: "Inn"), delete("Ddd"), delete("Eee")],
        [move("Xxx", to: "Fff"), move("Fff", to: "Eee"), delete("Eee")],
        [move("Xxx", to: "Fff"), move("Fff", to: "Ddd"), delete("Ddd")],
        [move("Xxx", to: "Eee"), move("Xxx", to: "Ddd"), delete("Ddd")],
        [
            .insertNode(.init(
                node: PenNode(id: "New", common: .init(), kind: .frame(.init())), parentID: "Fff", index: nil,
                pageID: nil
            )),
            move("Xxx", to: "New"), delete("Fff"),
        ],
        [move("Xxx", to: nil, page: "pg2"), .deletePage(.init(pageID: "pg2", instances: .refuse))],
        [move("Xxx", to: "Ggg"), .deletePage(.init(pageID: "pg2", instances: .refuse))],
    ])
    func refused(operations: [EditOperation]) throws {
        let document = try document()

        expectRefusal("nodeLocked") { try EditPlanner.refuseLockedWrites(operations, in: document) }
    }

    @Test("A locked node moved out of the way is not removed", arguments: [
        [move("Xxx", to: "Fff"), delete("Ddd")],
        [move("Xxx", to: nil), delete("Ddd")],
        [move("Xxx", to: "Fff"), delete("Ddd"), delete("Eee")],
        [move("Xxx", to: "Ggg"), delete("Ddd")],
        [move("Xxx", to: "Eee"), move("Xxx", to: "Fff"), delete("Eee")],
    ])
    func allowed(operations: [EditOperation]) throws {
        let document = try document()

        try EditPlanner.refuseLockedWrites(operations, in: document)
        for operation in operations {
            try document.apply(operation)
        }

        #expect(document.node(id: "Lok") != nil)
    }
}
