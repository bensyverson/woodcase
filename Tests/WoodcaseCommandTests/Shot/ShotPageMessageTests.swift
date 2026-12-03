//
//  ShotPageMessageTests.swift
//  WoodcaseCommandTests
//

import Foundation
import Testing

/// What `shot` says about a file of several pages.
struct ShotPageMessageTests {
    private func fixture() throws -> CommandFixture {
        let fixture = try CommandFixture(fixture: "batch.pen")
        try Data(#"""
        {"version":"2.26","children":[
         {"type":"page","id":"pgOne","name":"Home","children":[
          {"type":"frame","id":"redA1","name":"Red","width":50,"height":50,"fill":"#FF0000"}]},
         {"type":"page","id":"pgTwo","name":"   ","children":[
          {"type":"frame","id":"bluB1","name":"Blue","width":50,"height":50,"fill":"#0000FF"}]}]}
        """#.utf8).write(to: fixture.file)
        return fixture
    }

    @Test("An outline on another page is refused as such, naming no ancestor that cannot exist")
    func outlineAcrossPages() throws {
        let fixture = try fixture()
        let out = fixture.root.appendingPathComponent("a.png").path
        let run = try fixture.run("shot", fixture.file.path, "redA1", "--outline", "bluB1", "--out", out)

        #expect(run.status == 2, "\(run.stderr)")
        #expect(run.stderr.contains("on another page"), "\(run.stderr)")
        #expect(!run.stderr.contains("contains both"), "\(run.stderr)")
        #expect(run.stderr.contains("woodcase shot"), "\(run.stderr)")
    }

    @Test("The list of nodes names a blank page as unnamed, and later pages' nodes by path")
    func noNode() throws {
        let fixture = try fixture()
        let run = try fixture.run("shot", fixture.file.path, "--out", fixture.root.appendingPathComponent("a.png").path)

        #expect(run.status == 2, "\(run.stderr)")
        #expect(run.stderr.contains("Page (unnamed) (pgTwo)"), "\(run.stderr)")
        #expect(run.stderr.contains("#pgTwo/Blue  bluB1"), "\(run.stderr)")
    }
}
