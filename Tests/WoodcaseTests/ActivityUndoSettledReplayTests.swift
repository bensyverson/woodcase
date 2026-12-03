//
//  ActivityUndoSettledReplayTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A row the document itself explains returns the file to a state it held, so `undo`
/// replays it as a session's undo does, past no guard on what an author may write.
@MainActor
struct ActivityUndoSettledReplayTests {
    /// Two components that hold each other, as only a file written elsewhere can.
    private static let loop = #"""
    {"version":"2.26","children":[
     {"type":"frame","id":"cmpA1","reusable":true,"width":10,"height":10,"children":[{"type":"ref","id":"refB1","ref":"cmpB1"}]},
     {"type":"frame","id":"cmpB1","reusable":true,"width":10,"height":10,"children":[{"type":"ref","id":"refA1","ref":"cmpA1"}]}]}
    """#

    @Test("Undoing the delete that broke a component loop puts the loop back")
    func restoresALoop() async throws {
        let fixture = try SaveFixture()
        defer { fixture.remove() }
        let url = fixture.directory.appendingPathComponent("loop.pen")
        try PenParser.encodeForFile(PenParser.parse(Data(Self.loop.utf8))).write(to: url)
        try await PenFileTransaction.run(at: url, identity: "ana", log: fixture.log) { _, recorder in
            try recorder.apply(.deleteNode(.init(nodeID: "refA1")))
        }

        let result = try await PenFileTransaction.run(at: url, identity: "ana", log: fixture.log) { document, recorder in
            try ActivityUndo.reverse(in: document, through: recorder, editing: url, log: fixture.log, identity: "ana")
        }.value

        #expect(result.undone.count == 1)
        #expect(try EditableDocument(from: PenParser.parse(contentsOf: url)).children["cmpB1"] == ["refA1"])
    }
}
