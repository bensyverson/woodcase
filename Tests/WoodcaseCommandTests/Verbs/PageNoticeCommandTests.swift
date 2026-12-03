//
//  PageNoticeCommandTests.swift
//  WoodcaseCommandTests
//

import Foundation
import Testing

/// A verb that covers only the first page of a document of several says so, once; a verb
/// that covers them all says nothing.
struct PageNoticeCommandTests {
    private static let twoPages = #"""
    {"version":"2.26","children":[
     {"type":"page","id":"pgOne","name":"Home","children":[
      {"type":"frame","id":"board","name":"Board","width":50,"height":50,"fill":"#FF0000"}]},
     {"type":"page","id":"pgTwo","name":"Parts"}]}
    """#

    private func fixture() throws -> CommandFixture {
        let fixture = try CommandFixture(fixture: "batch.pen")
        try Data(Self.twoPages.utf8).write(to: fixture.file)
        return fixture
    }

    @Test("A verb covering every page says nothing about pages", arguments: [["tree"], ["get"], ["lint"]])
    func covers(verb: [String]) throws {
        let fixture = try fixture()
        let file = fixture.file.path
        let run = verb[0] == "get" ? try fixture.run("get", file, "Board") : try fixture.run(verb[0], file)

        #expect(run.status != 4, "\(run.stderr)")
        #expect(!run.stderr.contains("has 2 pages"), "stderr: \(run.stderr)")
    }

    @Test("A verb that skips pages says so, exactly once", arguments: [["react"], ["swiftui"]])
    func says(verb: [String]) throws {
        let fixture = try fixture()
        let output = fixture.root.appendingPathComponent("out").path
        let file = fixture.file.path
        let run = try fixture.run("generate", verb[0], file, "--output", output)

        #expect(run.status == 0, "\(run.stderr)")
        #expect(run.stderr.components(separatedBy: "has 2 pages").count == 2, "stderr: \(run.stderr)")
    }
}
