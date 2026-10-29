//
//  LockCommandTests.swift
//  WoodcaseCommandTests
//

import ArgumentParser
import Foundation
import Testing
import Woodcase
@testable import WoodcaseCommandCore

/// The CLI refuses to write a locked node, naming the command that unlocks it, and
/// unlocks it when asked (Ben's ruling of 2026-10-28, leaf `jN9tjN`).
@Suite("The CLI refuses writes to a locked node")
struct LockCommandTests {
    /// The file as it stands on disk.
    private func written(_ fixture: CommandFixture) throws -> PenDocument {
        try PenParser.parse(contentsOf: fixture.file)
    }

    @Test("set, rm and mv on a locked node are usage errors that name the unlock, and write nothing")
    func verbsAreRefused() throws {
        let fixture = try CommandFixture(fixture: "locked.pen")
        let before = try written(fixture)
        let unlock = "woodcase set \(fixture.file.path) 'Board/Card' common.locked=false"
        let runs = try [
            fixture.run("set", fixture.file.path, "Board/Card", "common.opacity=0.5", "--as", "t"),
            fixture.run("set", fixture.file.path, "Board/Card/Title", "kind.width=80", "--as", "t"),
            fixture.run("rm", fixture.file.path, "Board/Card", "--as", "t"),
            fixture.run("mv", fixture.file.path, "Board/Loose", "Board/Card", "--as", "t"),
        ]
        for run in runs {
            #expect(run.status == ExitCode.usage.rawValue, "\(run.stderr)")
            #expect(run.stderr.contains(unlock), "\(run.stderr)")
        }
        #expect(try written(fixture) == before)
    }

    @Test("override inside a locked instance is refused, naming the instance's unlock")
    func overrideIsRefused() throws {
        let fixture = try CommandFixture(fixture: "locked.pen")
        let run = try fixture.run("override", fixture.file.path, "Board/Badge/Dot", "fill=#FF0000", "--as", "t")
        #expect(run.status == ExitCode.usage.rawValue)
        #expect(run.stderr.contains("woodcase set \(fixture.file.path) 'Board/Badge' common.locked=false"), "\(run.stderr)")
    }

    @Test("Unlocking is allowed, and the write after it lands")
    func unlockThenWrite() throws {
        let fixture = try CommandFixture(fixture: "locked.pen")
        let refused = try fixture.run("set", fixture.file.path, "Board/Card", "common.opacity=0.5", "--as", "t")
        #expect(refused.status == ExitCode.usage.rawValue)

        let unlock = try fixture.run("set", fixture.file.path, "Board/Card", "common.locked=false", "--as", "t")
        #expect(unlock.status == 0, "\(unlock.stderr)")
        let write = try fixture.run("set", fixture.file.path, "Board/Card", "common.opacity=0.5", "--as", "t")
        #expect(write.status == 0, "\(write.stderr)")

        let card = try #require(EditableDocument(from: written(fixture)).node(id: "Crd01"))
        #expect(card.isLocked == false)
        #expect(card.common.opacity == .literal(0.5))
    }
}
