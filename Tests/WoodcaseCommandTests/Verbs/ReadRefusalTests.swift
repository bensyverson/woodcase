//
//  ReadRefusalTests.swift
//  WoodcaseCommandTests
//

import Foundation
import Testing

/// `find` and `tree` refuse a question no node could answer, rather than answering it
/// with an empty match or a column of dashes (audit F2).
@Suite("Reads refuse a question no node could answer")
struct ReadRefusalTests {
    // MARK: - find: members of rect and absRect

    @Test("find refuses a rect member the rect lacks, and names the one it was a prefix of")
    func findRefusesRectMember() throws {
        let fixture = try CommandFixture(fixture: "banking.pen")
        let run = try fixture.run("find", fixture.file.path, "r => r.rect.w > 10")
        #expect(run.status == 2, "\(run.stderr)")
        #expect(run.stdout.isEmpty, "\(run.stdout)")
        #expect(run.stderr.contains("r.rect.width"), "\(run.stderr)")
        #expect(run.stderr.contains("height, width, x, y"), "\(run.stderr)")
    }

    @Test("find refuses an absRect member the rect lacks and lists the members")
    func findRefusesAbsRectMember() throws {
        let fixture = try CommandFixture(fixture: "banking.pen")
        let run = try fixture.run("find", fixture.file.path, "r => r.absRect.q > 10")
        #expect(run.status == 2, "\(run.stderr)")
        #expect(run.stderr.contains("r.absRect has no q"), "\(run.stderr)")
        #expect(run.stderr.contains("height, width, x, y"), "\(run.stderr)")
    }

    // MARK: - --props paths no node type defines

    @Test("tree refuses a --props path no node type defines, with the near path")
    func treeRefusesUndefinedPath() throws {
        let fixture = try CommandFixture(fixture: "banking.pen")
        let run = try fixture.run("tree", fixture.file.path, "ydTfa", "--props", "kind.contnet")
        #expect(run.status == 2, "\(run.stderr)")
        #expect(run.stdout.isEmpty, "\(run.stdout)")
        #expect(run.stderr.contains("did you mean `kind.content`?"), "\(run.stderr)")
    }

    @Test("tree refuses an unprefixed --props path and names the prefixed one")
    func treeRefusesUnprefixedPath() throws {
        let fixture = try CommandFixture(fixture: "banking.pen")
        let run = try fixture.run("tree", fixture.file.path, "--props", "content")
        #expect(run.status == 2, "\(run.stderr)")
        #expect(run.stderr.contains("did you mean `kind.content`?"), "\(run.stderr)")
    }

    @Test("find refuses a --props path no node type defines, with the near path")
    func findRefusesUndefinedPath() throws {
        let fixture = try CommandFixture(fixture: "banking.pen")
        let run = try fixture.run("find", fixture.file.path, "r => true", "--props", "kind.contnet")
        #expect(run.status == 2, "\(run.stderr)")
        #expect(run.stdout.isEmpty, "\(run.stdout)")
        #expect(run.stderr.contains("did you mean `kind.content`?"), "\(run.stderr)")
    }
}
