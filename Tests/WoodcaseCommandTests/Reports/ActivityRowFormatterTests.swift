//
//  ActivityRowFormatterTests.swift
//  WoodcaseCommandTests
//

import Foundation
import Testing
import Woodcase
@testable import WoodcaseCommandCore

/// The one-row-per-event listing `woodcase activity` and `woodcase undo` print.
///
/// The shape changed with the one row shape (leaf 3HsmAU): the `" | "` separators, the
/// local clock time and the padded verb gave way to a header row, the log's own UTC
/// time, cells joined by two spaces under the shared cell rule, and the address last —
/// path, then id.
@Suite("Activity row formatting")
struct ActivityRowFormatterTests {
    private static func event(
        time: String = "2026-01-01T16:31:04.000Z",
        identity: String = "ana",
        op: ActivityEvent.Kind = .set,
        paths: [String] = ["layout-vertical/first"]
    ) throws -> ActivityEvent {
        let date = try Date(time, strategy: ActivityEvent.timeFormat)
        return ActivityEvent(
            time: date,
            identity: identity,
            file: URL(fileURLWithPath: "/tmp/demo.pen"),
            op: op,
            nodes: paths.indices.map { "id\($0)" },
            paths: paths,
            revision: "rev1"
        )
    }

    @Test("The header names the columns: time, who, op, nodes, path, id")
    func headerNamesColumns() {
        #expect(ActivityRowFormatter.header == "time  who  op  nodes  path  id")
    }

    @Test("A row is the log's own time, the identity, the verb, the count, the path and the id")
    func rendersColumns() throws {
        let row = try ActivityRowFormatter.row(for: Self.event())
        #expect(row == "2026-01-01T16:31:04.000Z  ana  set  1  layout-vertical/first  id0")
    }

    @Test("A path with spaces is JSON-quoted, so the id is still the last cell")
    func pathWithSpacesIsQuoted() throws {
        let row = try ActivityRowFormatter.row(for: Self.event(paths: ["banking-home/status bar"]))
        #expect(RowCell.cells(in: row) == [
            "2026-01-01T16:31:04.000Z", "ana", "set", "1", "banking-home/status bar", "id0",
        ])
    }

    @Test("Several nodes count in the nodes cell; the row names the first")
    func multiplePathsShowFirstAndCount() throws {
        let row = try ActivityRowFormatter.row(for: Self.event(paths: ["a/one", "a/two", "a/three"]))
        #expect(RowCell.cells(in: row).suffix(3) == ["3", "a/one", "id0"])
    }

    @Test("An event that touches no node shows - for its path and id")
    func noPathsShowDash() throws {
        let row = try ActivityRowFormatter.row(for: Self.event(paths: []))
        #expect(RowCell.cells(in: row).suffix(3) == ["0", nil, nil])
    }

    @Test("An unattributed event shows - for its identity, never an empty cell")
    func unattributedShowsDash() throws {
        let row = try ActivityRowFormatter.row(for: Self.event(identity: ActivityEvent.unattributed))
        #expect(RowCell.cells(in: row)[1] == nil)
        #expect(RowCell.cells(in: row).count == 6)
    }

    @Test("text(_:) is the header and one row per event, in the order given, with no trailing newline")
    func textJoinsRowsInOrder() throws {
        let text = try ActivityRowFormatter.text([Self.event(op: .set), Self.event(op: .rm)])
        let lines = text.components(separatedBy: "\n")

        #expect(lines.count == 3)
        #expect(lines[0] == ActivityRowFormatter.header)
        #expect(lines[1].contains("  set  "))
        #expect(lines[2].contains("  rm  "))
        #expect(!text.hasSuffix("\n"))
    }

    @Test("text(_:) of an empty list is empty: no header over nothing")
    func textOfEmptyListIsEmpty() {
        #expect(ActivityRowFormatter.text([]).isEmpty)
    }
}
