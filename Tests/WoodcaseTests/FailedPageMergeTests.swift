//
//  FailedPageMergeTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A file merge that changes the page's header applies page operations before the node
/// merge's. One that fails must take those back too.
@MainActor
struct FailedPageMergeTests {
    /// The library's merge with a delete of no node appended, so the merge fails after
    /// every real operation has applied.
    private struct FailingMerger: DocumentMerger {
        func merge(base: EditableDocument, ours: EditableDocument, theirs: EditableDocument) -> MergeResult {
            var result = DocumentMerge.merge(base: base, ours: ours, theirs: theirs)
            result.operations.append(.deleteNode(EditOperation.DeleteNode(nodeID: "gone1")))
            return result
        }
    }

    private static func file(_ id: String, _ name: String) throws -> PenDocument {
        try PenParser.parse(Data(#"""
        {"version":"2.26","children":[{"type":"page","id":"\#(id)","name":"\#(name)","children":[
        {"id":"comp1","type":"frame","reusable":true,"width":50,"height":50},
        {"id":"inst1","type":"ref","ref":"comp1"}]}]}
        """#.utf8))
    }

    @Test("A file merge that fails leaves a document whose page the file changed as it was", arguments: ["pgOne", "pgNew"])
    func failedMergeRestores(id: String) throws {
        let before = try Self.file("pgOne", "Home")
        let session = DocumentSession(
            document: before, author: Author(name: "ana", peerID: PeerID(rawValue: "ana")),
            merger: FailingMerger()
        )

        #expect(throws: EditingError.nodeNotFound(id: "gone1")) {
            _ = try session.commitFile(Self.file(id, "Renamed"), author: nil)
        }

        #expect(session.document.materialize() == before)
    }
}
