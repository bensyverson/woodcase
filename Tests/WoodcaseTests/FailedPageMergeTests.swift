//
//  FailedPageMergeTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A file merge takes the file's pages before it applies its operations. One that fails
/// must put them back before it takes its operations back: a node the file moved between
/// pages would otherwise be refused, or let go, on the way back.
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

    private static func file(_ json: String) throws -> PenDocument {
        try PenParser.parse(Data(#"{"version":"2.26","children":[\#(json)]}"#.utf8))
    }

    private static let box = #"{"id":"rect1","type":"rectangle","width":5,"height":5}"#
    private static let component = #"{"id":"comp1","type":"frame","reusable":true,"width":50,"height":50}"#
    private static let instance = #"{"id":"inst1","type":"ref","ref":"comp1"}"#

    private static func onePage() throws -> PenDocument {
        try file(#"{"type":"page","id":"pgOne","name":"Home","children":[\#(box),\#(component),\#(instance)]}"#)
    }

    private static func twoPages() throws -> PenDocument {
        try file(#"""
        {"type":"page","id":"pgOne","name":"Home","children":[\#(box),\#(instance)]},
        {"type":"page","id":"pgTwo","name":"Parts","children":[\#(component)]}
        """#)
    }

    @Test(
        "A file merge that fails leaves a document whose component the file moved as it was",
        arguments: [false, true], [false, true]
    )
    func failedMergeRestores(movingBack: Bool, collaborative: Bool) throws {
        let (before, after) = try movingBack ? (Self.twoPages(), Self.onePage()) : (Self.onePage(), Self.twoPages())
        let session = DocumentSession(
            document: before, author: Author(name: "ana", peerID: PeerID(rawValue: "ana")),
            collaborative: collaborative, merger: FailingMerger()
        )

        #expect(throws: EditingError.nodeNotFound(id: "gone1")) {
            _ = try session.commitFile(after, author: nil)
        }

        #expect(session.document.materialize() == before)
    }
}
