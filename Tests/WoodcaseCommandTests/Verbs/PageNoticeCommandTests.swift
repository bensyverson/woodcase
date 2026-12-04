//
//  PageNoticeCommandTests.swift
//  WoodcaseCommandTests
//

import Foundation
import Testing

/// Every verb covers every page of a document of several, so none of them says anything
/// about pages.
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

    @Test("Code generation covers every page, so it says nothing about pages", arguments: [["react"], ["swiftui"]])
    func generationSaysNothing(verb: [String]) throws {
        let fixture = try fixture()
        let output = fixture.root.appendingPathComponent("out").path
        let file = fixture.file.path
        let run = try fixture.run("generate", verb[0], file, "--output", output)

        #expect(run.status == 0, "\(run.stderr)")
        #expect(!run.stderr.contains("has 2 pages"), "stderr: \(run.stderr)")
        #expect(!run.stderr.contains("notice:"), "stderr: \(run.stderr)")
    }
}
