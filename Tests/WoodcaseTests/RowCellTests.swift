//
//  RowCellTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// The one cell rule every row listing shares: a cell with whitespace is JSON-quoted,
/// `-` is absent, a literal `-` is quoted, and a plain cell stays bare.
struct RowCellTests {
    // MARK: - Text cells

    @Test("A plain cell stays bare, byte for byte — a backslash included")
    func plainCellIsBare() {
        #expect(RowCell.text("Card") == "Card")
        #expect(RowCell.text(#"\$24,562.80"#) == #"\$24,562.80"#)
        #expect(RowCell.text("banking-home/header") == "banking-home/header")
    }

    @Test("A cell with whitespace is JSON-quoted, so it cannot split a row")
    func whitespaceIsQuoted() {
        #expect(RowCell.text("Good morning") == #""Good morning""#)
        #expect(RowCell.text("banking-home / Dark") == #""banking-home / Dark""#)
        #expect(RowCell.text("tab\there") == #""tab\there""#)
        #expect(RowCell.text("two\nlines") == #""two\nlines""#)
    }

    @Test("Absent is -, and a literal - or an empty string is quoted so it cannot read as absent")
    func absentAndLiteralDash() {
        #expect(RowCell.text(nil) == "-")
        #expect(RowCell.text("-") == #""-""#)
        #expect(RowCell.text("") == #""""#)
    }

    @Test("A cell that opens with a quote is quoted, so it cannot read as a quoted cell")
    func leadingQuoteIsQuoted() {
        #expect(RowCell.text(#""hi"#) == #""\"hi""#)
    }

    // MARK: - Property value cells

    @Test("A property value prints in the form set takes back")
    func valueCells() {
        #expect(RowCell.value(.string(#"\$24,562.80"#)) == #"\$24,562.80"#)
        #expect(RowCell.value(.string("Good morning")) == #""Good morning""#)
        #expect(RowCell.value(.string("#ff8800")) == "#ff8800")
        #expect(RowCell.value(.int(240)) == "240")
        #expect(RowCell.value(.double(12)) == "12")
        #expect(RowCell.value(.double(0.333)) == "0.333")
        #expect(RowCell.value(.bool(true)) == "true")
        #expect(RowCell.value(.null) == "-")
        #expect(RowCell.value(nil) == "-")
    }

    @Test("A string set would read as something else is quoted")
    func lookalikeStringsAreQuoted() {
        #expect(RowCell.value(.string("240")) == #""240""#)
        #expect(RowCell.value(.string("-12")) == #""-12""#)
        #expect(RowCell.value(.string("true")) == #""true""#)
        #expect(RowCell.value(.string("null")) == #""null""#)
        #expect(RowCell.value(.string("[x")) == #""[x""#)
        #expect(RowCell.value(.string("{x")) == #""{x""#)
        #expect(RowCell.value(.string("-")) == #""-""#)
    }

    @Test("A container is compact JSON with no whitespace, so it stays one cell and parses back")
    func containerIsOneToken() throws {
        let value = AnyCodable.dictionary(["fontFamily": .string("Open Sans"), "size": .int(12)])
        let cell = RowCell.value(value)
        let space = #"\u0020"#
        #expect(cell == #"{"fontFamily":"Open"# + space + #"Sans","size":12}"#)
        #expect(!cell.contains { $0.isWhitespace })
        let decoded = try JSONDecoder().decode(AnyCodable.self, from: Data(cell.utf8))
        #expect(decoded == value)
    }

    // MARK: - Reading a row back

    @Test("A row reads back cell by cell: quoted cells decoded, - as absent, indentation ignored")
    func rowReadsBack() {
        let line = #"  "banking-home / Dark"  frame  -  "-"  \$5  Id1"#
        #expect(RowCell.cells(in: line) == ["banking-home / Dark", "frame", nil, "-", #"\$5"#, "Id1"])
    }

    @Test("Any cells, laid out as a table, read back as themselves")
    func tableRoundTrips() {
        let rows: [[String?]] = [
            ["name", "text", "id"],
            ["Card", "Good morning", "Crd01"],
            ["a \"quoted\" one", nil, "-"],
            ["", "tab\there", #"\$24,562.80"#],
        ]
        let text = AlignedTable.text(rows.map { $0.map(RowCell.text) })
        let back = text.split(separator: "\n").map { RowCell.cells(in: String($0)) }
        #expect(back == rows)
    }

    // MARK: - Layout

    @Test("An unaligned table joins cells by two spaces and pads nothing")
    func unalignedTable() {
        let text = AlignedTable.text([["severity", "id"], ["error", "Id1"]], aligned: false)
        #expect(text == "severity  id\nerror  Id1")
    }
}
