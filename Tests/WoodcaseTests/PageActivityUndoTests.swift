//
//  PageActivityUndoTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// ``ActivityUndo`` over page rows read back from a log on disk. The rows are appended
/// by hand, since no transaction writes a file of several pages yet.
@MainActor
struct PageActivityUndoTests {
    private struct Bench {
        let directory: URL
        let url: URL
        let log: ActivityLog
        let document: EditableDocument

        @MainActor
        init() throws {
            directory = FileManager.default.temporaryDirectory.appendingPathComponent("PageActivityUndo-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            url = directory.appendingPathComponent("pages.pen")
            try Data().write(to: url)
            log = ActivityLog(home: directory.appendingPathComponent("home"))
            document = try EditableDocument(from: PageProofFixture.document())
        }

        /// One command: the operations under one batch, appended to the log.
        @MainActor
        func run(_ operations: [EditOperation], batch: String, as identity: String = "ana") async throws {
            let recorder = ActivityRecorder(document: document, file: url, identity: identity, batch: batch)
            for operation in operations {
                try recorder.apply(operation)
            }
            try await log.append(recorder.events)
        }

        /// `woodcase undo`'s walk, its own rows appended.
        @MainActor
        func undo(_ batch: String) async throws -> ActivityUndo.Result {
            let recorder = ActivityRecorder(document: document, file: url, identity: "ana", batch: batch)
            let result = try ActivityUndo.reverse(in: document, through: recorder, editing: url, log: log, identity: "ana")
            try await log.append(recorder.events)
            return result
        }

        func remove() {
            try? FileManager.default.removeItem(at: directory)
        }
    }

    private static let commands: [[EditOperation]] = [
        [
            .insertPage(EditOperation.InsertPage(page: PenPage(id: "pgNew", name: "New"), index: 1)),
            .insertNode(EditOperation.InsertNode(
                node: PenNode(id: "new01", common: PenNodeCommon(), kind: .rectangle(PenNode.RectangleData())),
                pageID: "pgNew"
            )),
        ],
        [.updatePage(EditOperation.UpdatePage(pageID: "pgSix", name: "Renamed", extras: PenExtras()))],
        [.movePage(EditOperation.MovePage(pageID: "pgSix", index: 0))],
        [.moveNode(EditOperation.MoveNode(nodeID: "rect1", pageID: "pgSix"))],
        [.deletePage(EditOperation.DeletePage(pageID: "pgTwo", instances: .detach))],
    ]

    @Test("Each page command is undone in turn, back to the original bytes")
    func undoesPageCommands() async throws {
        let bench = try Bench()
        defer { bench.remove() }
        var states: [Data] = []
        for (index, command) in Self.commands.enumerated() {
            try states.append(PageProofFixture.bytes(bench.document))
            try await bench.run(command, batch: "b\(index)")
        }

        for (index, state) in states.enumerated().reversed() {
            let result = try await bench.undo("u\(index)")
            #expect(result.stopped == nil)
            #expect(result.undone.count == Self.commands[index].count)
            #expect(try PageProofFixture.bytes(bench.document) == state, "undo of command \(index)")
        }
        #expect(try await bench.undo("last").undone.isEmpty)
    }

    @Test("Another identity's page row stops the walk and is named by the page")
    func blockedByAPageRow() async throws {
        let bench = try Bench()
        defer { bench.remove() }
        try await bench.run(Self.commands[2], batch: "a")
        try await bench.run(Self.commands[1], batch: "b", as: "bo")

        let result = try await bench.undo("u")

        #expect(result.undone.isEmpty)
        guard case let .blockedByOther(event) = result.stopped else {
            Issue.record("expected bo to block, not \(String(describing: result.stopped))")
            return
        }
        #expect(event.nodes == ["pgSix"])
        #expect(event.paths == ["Renamed"])
    }
}
