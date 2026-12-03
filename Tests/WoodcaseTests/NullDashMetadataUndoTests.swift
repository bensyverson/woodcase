//
//  NullDashMetadataUndoTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A whole-object metadata write of a `null` dash is keyed and undone as the node stores
/// it — the empty list on a `ref`, no key on a type that dashes — not as it was written.
@MainActor
struct NullDashMetadataUndoTests {
    private static let ana = Author(name: "ana", peerID: PeerID(rawValue: "ana"))

    private static func session() throws -> DocumentSession {
        let source = try PenParser.parse(Data(##"""
        {"version":"2.26","children":[
         {"type":"frame","id":"Cmp01","reusable":true,"strokeDash":[8,4],"children":[]},
         {"type":"ref","id":"Ref02","ref":"Cmp01"},
         {"type":"rectangle","id":"Rec03","strokeDash":[2,3]}]}
        """##.utf8))
        return DocumentSession(document: source, author: ana)
    }

    /// A write of `nodeID`'s whole metadata with a `null` dash, in either spelling.
    private static func nullDash(_ nodeID: String, as spelling: String, in document: EditableDocument) throws -> EditOperation {
        var node = try #require(document.node(id: nodeID))
        var metadata = PenMetadata(type: "woodcase")
        metadata[woodcase: .strokeDash] = .null
        if spelling == "updateCommon" {
            node.common.metadata = metadata
            return .updateCommon(.init(nodeID: nodeID, common: node.common))
        }
        return .setProperties(.init(nodeID: nodeID, properties: ["common.metadata": .dictionary(metadata.object)]))
    }

    @Test(
        "Undoing a whole-metadata write of a null dash gives the node back as it was",
        arguments: ["Ref02", "Rec03"], ["updateCommon", "setProperties"]
    )
    func undo(nodeID: String, spelling: String) throws {
        let session = try Self.session()
        let before = try #require(session.document.node(id: nodeID))
        let operation = try Self.nullDash(nodeID, as: spelling, in: session.document)
        try session.submit(.local(LocalEdit(operations: [operation])))
        try #require(session.document.node(id: nodeID) != before)

        try session.submit(.undo)

        #expect(session.document.node(id: nodeID) == before)
    }

    @Test(
        "A whole-metadata write of a null dash on a clear ref is keyed by the dash it stores",
        arguments: ["updateCommon", "setProperties"]
    )
    func keys(spelling: String) throws {
        let session = try Self.session()
        let nodeID = "Ref02"
        let operation = try Self.nullDash(nodeID, as: spelling, in: session.document)

        let keys = try ChangeKey.keys(of: operation.normalized(in: session.document), in: session.document)

        #expect(keys.contains(.property(node: nodeID, path: "common.metadata.woodcase.strokeDash")), "\(keys)")
    }
}
