//
//  TouchedNodeInstanceTests.swift
//  WoodcaseCommandTests
//

import Foundation
import Testing
import Woodcase
@testable import WoodcaseCommandCore

/// A write that reports node revisions per node names a node inside an instance too,
/// with the outer instance's rev, as `set` and `override` report it at the same address.
@Suite("touched nodes inside an instance")
struct TouchedNodeInstanceTests {
    @MainActor
    @Test("scale at an address inside an instance prints the outer instance's rev, in text and JSON")
    func scaleInsideAnInstance() throws {
        let fixture = try CommandFixture(fixture: "addressing-nested-instance.pen")
        let address = "Card1/Btn02/Lbl02"
        let run = try fixture.run("scale", fixture.file.path, address, "--by", "2", "--as", "ana", "--json")
        #expect(run.status == 0, "\(run.stderr)")
        let object = try #require(JSONSerialization.jsonObject(with: Data(run.stdout.utf8)) as? [String: Any])
        let nodes = try #require(object["nodes"] as? [[String: Any]], "\(run.stdout)")
        let document = try EditableDocument(from: PenParser.parse(contentsOf: fixture.file))
        let outer = try #require(document.revision(of: "Card1"))

        #expect(nodes.count == 1, "\(run.stdout)")
        #expect(nodes.first?["nodeRevision"] as? String == outer, "\(run.stdout)")
        #expect(nodes.first?["id"] as? String == address, "\(run.stdout)")
        #expect(nodes.first?["path"] as? String == "Page/Card/Row/Button/Label", "\(run.stdout)")

        let text = try fixture.run("scale", fixture.file.path, address, "--by", "2", "--as", "ana")
        let after = try EditableDocument(from: PenParser.parse(contentsOf: fixture.file))
        let line = try #require(text.stdoutLines.first { $0.hasPrefix("rev  ") }, "\(text.stdout)")
        #expect(try line.hasSuffix("  \(#require(after.revision(of: "Card1")))"), "\(text.stdout)")
    }
}
