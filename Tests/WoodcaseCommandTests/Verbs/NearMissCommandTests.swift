//
//  NearMissCommandTests.swift
//  WoodcaseCommandTests
//

import Foundation
import Testing

/// The verbs answer a typo with the thing it was near, end to end through the binary.
@Suite("woodcase near misses")
struct NearMissCommandTests {
    @Test("set content=Go leads with kind.content and does not print the whole vocabulary")
    func setContent() throws {
        let fixture = try CommandFixture(fixture: "codegen-forwarding-props.pen")
        let run = try fixture.run("set", fixture.file.path, "Lbl01", "content=Go", "--as", "ana")
        #expect(run.status == 2, "\(run.stderr)")
        #expect(run.stderr.contains("did you mean `kind.content`?"), "\(run.stderr)")
        #expect(run.stderr.contains("woodcase schema text"), "\(run.stderr)")
        #expect(run.stderr.split(separator: "`").count < 40, "\(run.stderr)")
    }

    @Test("set kind.contnet=Go leads with kind.content")
    func setTypo() throws {
        let fixture = try CommandFixture(fixture: "codegen-forwarding-props.pen")
        let run = try fixture.run("set", fixture.file.path, "Lbl01", "kind.contnet=Go", "--as", "ana")
        #expect(run.status == 2, "\(run.stderr)")
        #expect(run.stderr.contains("did you mean `kind.content`?"), "\(run.stderr)")
    }

    @Test("A mistyped child name names the near child")
    func getTypo() throws {
        let fixture = try CommandFixture(fixture: "codegen-forwarding-props.pen")
        let run = try fixture.run("get", fixture.file.path, "ActionButton/Labl")
        #expect(run.status != 0)
        #expect(run.stderr.contains("did you mean ActionButton/Label (Lbl01)?"), "\(run.stderr)")
    }
}
