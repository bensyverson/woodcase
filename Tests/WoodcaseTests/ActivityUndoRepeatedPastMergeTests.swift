//
//  ActivityUndoRepeatedPastMergeTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// `undo` one call at a time reaches every row below a merge row, though each earlier
/// call has moved the file off the revision the merge row recorded.
@MainActor
struct ActivityUndoRepeatedPastMergeTests {
    private static let json = #"""
    {"version":"2.26","children":[
     {"type":"rectangle","id":"r1","name":"one","width":1,"height":1},
     {"type":"rectangle","id":"r2","name":"two","width":1,"height":1},
     {"type":"rectangle","id":"r3","name":"three","width":1,"height":1}]}
    """#

    private static let ana = Author(name: "ana", peerID: PeerID(rawValue: "ana"))

    private static func rename(_ nodeID: String, _ name: String) -> EditOperation {
        .setProperties(.init(nodeID: nodeID, properties: ["common.name": .string(name)]))
    }

    private static func names(_ url: URL) throws -> [String?] {
        let document = try EditableDocument(from: PenParser.parse(contentsOf: url))
        return ["r1", "r2", "r3"].map { document.node(id: $0)?.common.name }
    }

    private static func undo(_ url: URL, _ fixture: SaveFixture) async throws -> ActivityUndo.Result {
        try await PenFileTransaction.run(at: url, identity: "ana", log: fixture.log) { document, recorder in
            try ActivityUndo.reverse(in: document, through: recorder, editing: url, log: fixture.log, identity: "ana")
        }.value
    }

    /// Ana's two unsaved renames, claude's write of a third node, and the app's merge and
    /// save; then, when `later` is set, one more of ana's renames saved after the merge.
    private static func merged(later: Bool, undoing: Bool = false, in fixture: SaveFixture) async throws -> URL {
        let url = fixture.directory.appendingPathComponent("twice.pen")
        try PenParser.encodeForFile(PenParser.parse(Data(json.utf8))).write(to: url)
        let session = try DocumentSession(document: PenParser.parse(contentsOf: url), author: ana, file: url, merger: .threeWay)
        var unsaved = try [
            session.submit(.local(LocalEdit(operations: [rename("r1", "first")]))),
            session.submit(.local(LocalEdit(operations: [rename("r2", "second")]))),
        ]
        if undoing {
            try unsaved.append(session.submit(.undo))
        }
        try await PenFileTransaction.run(at: url, identity: "claude", log: fixture.log) { _, recorder in
            try recorder.apply(rename("r3", "theirs"))
        }
        guard case let .fileChanged(found, lineage) = try await PenFileTransaction.save(
            session.snapshot(), changes: unsaved, to: url, log: fixture.log
        ) else {
            throw EditingError.nodeNotFound(id: "the save was expected to find the file changed")
        }
        try unsaved.append(session.submit(.file(found, author: lineage.writer)))
        try await PenFileTransaction.save(session.snapshot(), changes: unsaved, to: url, log: fixture.log)
        if later {
            try await PenFileTransaction.run(at: url, identity: "ana", log: fixture.log) { _, recorder in
                try recorder.apply(rename("r1", "later"))
            }
        }
        return url
    }

    @Test("One undo after another takes back each row below the merge, and keeps the folded-in work", arguments: [false, true])
    func oneAtATime(later: Bool) async throws {
        let fixture = try SaveFixture()
        defer { fixture.remove() }
        let url = try await Self.merged(later: later, in: fixture)
        var expected: [[String]] = [["first", "two", "theirs"], ["one", "two", "theirs"]]
        if later {
            expected.insert(["first", "second", "theirs"], at: 0)
        }

        for names in expected {
            let result = try await Self.undo(url, fixture)
            #expect(result.undone.count == 1)
            #expect(try Self.names(url) == names)
        }
        let last = try await Self.undo(url, fixture)

        #expect(last.undone.isEmpty)
        #expect(try Self.names(url) == ["one", "two", "theirs"])
    }

    @Test("A row the app undid before the merge is not counted as one a later call reversed")
    func undoneBeforeTheMerge() async throws {
        let fixture = try SaveFixture()
        defer { fixture.remove() }
        let url = try await Self.merged(later: false, undoing: true, in: fixture)
        try #require(try Self.names(url) == ["first", "two", "theirs"])

        let first = try await Self.undo(url, fixture)
        #expect(first.undone.count == 1)
        #expect(try Self.names(url) == ["one", "two", "theirs"])
        let second = try await Self.undo(url, fixture)

        #expect(second.undone.isEmpty, "undid \(second.undone.map(\.revision))")
        #expect(try Self.names(url) == ["one", "two", "theirs"])
    }
}
