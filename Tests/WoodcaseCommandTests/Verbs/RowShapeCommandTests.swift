//
//  RowShapeCommandTests.swift
//  WoodcaseCommandTests
//

import Foundation
import Testing
import Woodcase
@testable import WoodcaseCommandCore

/// One row shape across the list verbs: a header row, cells under the one cell rule,
/// the address last — and `get`'s header the same two lines a write acknowledges with.
@Suite("One row shape across the list verbs")
struct RowShapeCommandTests {
    @Test("A write's ack names the node path-then-id, the path JSON-quoted when it has a space")
    func ackQuotesPath() throws {
        let fixture = try CommandFixture(fixture: "banking.pen")
        let run = try fixture.run("set", fixture.file.path, "DLRXo", "common.name=status bar", "--as", "ana")
        #expect(run.status == 0)
        #expect(run.stdoutLines.first == #""banking-home/status bar"  DLRXo"#)
    }

    @Test("get opens with the ack's own two lines: path then id, then the node's rev")
    func getHeaderMatchesAck() throws {
        let fixture = try CommandFixture(fixture: "banking.pen")
        let run = try fixture.run("get", fixture.file.path, "ydTfa")
        #expect(run.status == 0)
        #expect(run.stdoutLines[0] == "#d4kAy/amount  ydTfa")
        #expect(run.stdoutLines[1].hasPrefix("rev  "))
    }

    @Test("get --instances lists rev, placement, path and id under a header, the id last")
    func instancesRows() throws {
        let fixture = try CommandFixture(fixture: "instances.pen")
        let run = try fixture.run("get", fixture.file.path, "Chip", "--instances")
        #expect(run.status == 0)
        #expect(run.stdoutLines[0] == "Chip  Cmp01")
        #expect(run.stdoutLines[1].hasPrefix("rev  "))
        #expect(run.stdoutLines[2].hasPrefix("docrev  "))
        #expect(run.stdoutLines[3] == "3 instances")
        #expect(RowCell.cells(in: run.stdoutLines[4]) == ["rev", "placement", "path", "id"])
        let ids = run.stdoutLines.dropFirst(5).map { RowCell.cells(in: $0).last ?? nil }
        #expect(ids == ["Zta01", "Alp01", "Mid01"])
    }

    @Test("lint prints a header, then severity, check, quoted message, path and id")
    func lintRows() throws {
        let fixture = try CommandFixture(fixture: "banking.pen")
        let run = try fixture.run("lint", fixture.file.path)
        #expect(RowCell.cells(in: run.lintBody[0]) == ["severity", "check", "message", "path", "id"])
        let bell = try #require(run.stdoutLines.first { $0.hasSuffix("  E97qI") })
        let cells = RowCell.cells(in: bell)
        #expect(cells.count == 5)
        #expect(cells[0] == "error")
        #expect(cells[1] == "broken-ref")
        #expect(cells[3] == "banking-home/header/bellBtn")
    }

    @Test("vars prints one row per variant under a header, the name last")
    func varsRows() throws {
        let fixture = try CommandFixture(fixture: "banking.pen")
        let run = try fixture.run("vars", fixture.file.path)
        #expect(run.status == 0)
        let lines = run.stdoutLines
        let header = try #require(lines.firstIndex(of: "variables")).advanced(by: 1)
        #expect(RowCell.cells(in: lines[header]) == ["type", "refs", "vars", "theme", "value", "name"])
        let rows = lines.map(RowCell.cells(in:))
        #expect(rows.contains(["color", "1", "1", "*", "#3d5a80", "accent"]))
        #expect(rows.contains(["color", "1", "1", "tint=sand", "#b7791f", "accent"]))
        #expect(rows.contains(["color", "0", "0", nil, "$accent", "focus"]))
    }

    @Test("activity prints a header, then the log's time, who, op, count, path and id")
    func activityRows() throws {
        let fixture = try CommandFixture(fixture: "banking.pen")
        _ = try fixture.run("set", fixture.file.path, "DLRXo", "common.name=status bar", "--as", "ana")
        let run = try fixture.run("activity", fixture.file.path)
        #expect(run.status == 0)
        #expect(run.stdoutLines[0] == ActivityRowFormatter.header)
        let cells = RowCell.cells(in: run.stdoutLines[1])
        #expect(cells.dropFirst() == ["ana", "set", "1", "banking-home/status bar", "DLRXo"])
    }

    @Test("undo prints activity's rows under its header, then the revision")
    func undoRows() throws {
        let fixture = try CommandFixture(fixture: "banking.pen")
        _ = try fixture.run("set", fixture.file.path, "DLRXo", "common.name=status bar", "--as", "ana")
        let run = try fixture.run("undo", fixture.file.path, "--as", "ana")
        #expect(run.status == 0)
        #expect(run.stdoutLines[0] == ActivityRowFormatter.header)
        #expect(RowCell.cells(in: run.stdoutLines[1]).suffix(2) == ["banking-home/status bar", "DLRXo"])
        #expect(run.stdoutLines[2].hasPrefix("docrev  "))
    }

    @Test("generate swiftui warns in the house diagnostic form, node last, like every other verb")
    func generateWarningsUseTheHouseForm() throws {
        let fixture = try CommandFixture(fixture: "banking.pen")
        // banking.pen sets Inter; seed it so the generate stays hermetic.
        try fixture.seedFontCache(family: "Inter", files: ["Inter[opsz,wght].ttf"])
        let output = fixture.root.appendingPathComponent("out", isDirectory: true)
        let run = try fixture.run("generate", "swiftui", fixture.file.path, "--output", output.path, "--name", "Acme")
        #expect(run.status == 0)
        let bell = try #require(run.stderr.split(separator: "\n").first { $0.contains("E97qI") })
        #expect(bell.hasPrefix("warning: [codeGen] "))
        #expect(bell.hasSuffix("(node: E97qI)"))
    }
}
