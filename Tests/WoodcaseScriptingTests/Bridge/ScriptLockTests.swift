//
//  ScriptLockTests.swift
//  WoodcaseScriptingTests
//

import Foundation
import Testing
import Woodcase
@testable import WoodcaseScripting

/// A script's writes to a locked node are refused with the lock's code, and an unlock
/// lets the next write through (Ben's ruling of 2026-10-28, leaf `jN9tjN`).
@Suite("doc's writes refuse a locked node")
struct ScriptLockTests {
    /// Runs a program over the locked fixture.
    private func run(_ program: String) throws -> (ScriptRun, EditableDocument) {
        let document = try ScriptFixture.document("locked.pen")
        let run = ScriptHost.run([.text(program, name: "<argv>")], over: document, remedy: .script)
        return (run, document)
    }

    @Test("set, rm, mv and override on a locked node throw nodeLocked, naming the unlock", arguments: [
        "doc.set('Board/Card', { 'common.opacity': 0.5 })",
        "doc.set('Board/Card/Title', { 'kind.width': 80 })",
        "doc.rm('Board/Card')",
        "doc.mv('Board/Loose', 'Board/Card')",
        "doc.override('Board/Badge/Dot', { fill: '#FF0000' })",
    ])
    func writesAreRefused(program: String) throws {
        let (run, document) = try run(program)
        let error = try #require(run.error, "\(program) should have thrown")
        #expect(error.code == "nodeLocked", "\(program): \(error.message)")
        #expect(error.message.contains("common.locked"))
        #expect(document.node(id: "Crd01")?.common.opacity == nil)
    }

    @Test("An unlock lets the write after it land")
    func unlockThenWrite() throws {
        let (run, document) = try run(
            """
            let refused = false
            try { doc.set('Board/Card', { 'common.opacity': 0.25 }) } catch (e) { refused = e.code === 'nodeLocked' }
            if (!refused) throw new Error('the locked card took a write')
            doc.set('Board/Card', { 'common.locked': false })
            doc.set('Board/Card', { 'common.opacity': 0.5 })
            """
        )
        #expect(run.error == nil, "\(run.error?.message ?? "")")
        #expect(document.node(id: "Crd01")?.common.opacity == .literal(0.5))
        #expect(document.node(id: "Crd01")?.isLocked == false)
    }
}
