//
//  RowCellCommandTests.swift
//  WoodcaseCommandTests
//

import Foundation
import Testing
import Woodcase
@testable import WoodcaseCommandCore

/// The cell rule end to end: what a row prints is what a later command takes back.
@Suite("Row cells round-trip through the binary")
struct RowCellCommandTests {
    @Test("A --props cell is the value set takes: $24,562.80 prints once-escaped, and writing it back changes nothing it means")
    func propsCellRoundTrips() throws {
        let fixture = try CommandFixture(fixture: "banking.pen")
        let read = try fixture.run("tree", fixture.file.path, "ydTfa", "--props", "kind.content")
        #expect(read.status == 0)
        let row = try #require(read.stdoutLines.last)
        let cells = RowCell.cells(in: row)
        let content = try #require(cells[cells.count - 2])
        #expect(content == #"\$24,562.80"#, "printed \(row)")

        let write = try fixture.run("set", fixture.file.path, "ydTfa", "kind.content=\(content)")
        #expect(write.status == 0)
        let again = try fixture.run("tree", fixture.file.path, "ydTfa", "--props", "kind.content")
        #expect(again.stdoutLines.last == row)
    }

    @Test("A --props value with spaces prints JSON-quoted, and the quoted cell writes back the same string")
    func quotedPropsCellRoundTrips() throws {
        let fixture = try CommandFixture(fixture: "banking.pen")
        #expect(try fixture.run("set", fixture.file.path, "ydTfa", "kind.content=Good morning").status == 0)
        let read = try fixture.run("tree", fixture.file.path, "ydTfa", "--props", "kind.content")
        let row = try #require(read.stdoutLines.last)
        #expect(row.contains(#""Good morning""#), "printed \(row)")

        #expect(try PropertyAssignment.parse(#"kind.content="Good morning""#).value == .string("Good morning"))
    }

    @Test("Every value cell parses back through set's value rules to the value it printed")
    func valueCellsParseBack() throws {
        let values: [AnyCodable] = [
            .string(#"\$24,562.80"#), .string("Good morning"), .string("240"), .string("true"),
            .string("-"), .string(""), .string("[x"), .string(#""quoted""#), .string("#ff8800"),
            .int(240), .double(0.333), .bool(false),
            .array([.string("Open Sans"), .int(2)]),
            .dictionary(["type": .string("color"), "color": .string("#000000")]),
        ]
        for value in values {
            let cell = RowCell.value(value)
            #expect(try PropertyAssignment.parse("k=" + cell).value == value, "\(value) printed \(cell)")
        }
    }
}
