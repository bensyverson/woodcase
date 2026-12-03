//
//  PageNoticeCommandTests.swift
//  WoodcaseCommandTests
//

import Foundation
import Testing

/// Every verb that reads a document of several pages says, once, that it only sees the
/// first.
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

    @Test("A read verb says it skips pages, exactly once", arguments: [["tree"], ["get"], ["react"], ["swiftui"]])
    func says(verb: [String]) throws {
        let fixture = try fixture()
        let output = fixture.root.appendingPathComponent("out").path
        let file = fixture.file.path
        let run = switch verb[0] {
        case "get": try fixture.run("get", file, "Board")
        case "react", "swiftui": try fixture.run("generate", verb[0], file, "--output", output)
        default: try fixture.run(verb[0], file)
        }

        #expect(run.status == 0, "\(run.stderr)")
        #expect(run.stderr.components(separatedBy: "has 2 pages").count == 2, "stderr: \(run.stderr)")
    }
}
