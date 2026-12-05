//
//  WriteRefusalTests.swift
//  WoodcaseCommandTests
//

import Foundation
import Testing
import Woodcase

/// `override`, `vars set --theme` and `imports set` refuse a write whose result would
/// be wrong, and write nothing (audit F2). Creating a theme option or pointing at a
/// file that is not there yet is legitimate, and takes a named flag.
@Suite("Writes refuse a result that would be wrong")
struct WriteRefusalTests {
    /// Runs a command that must refuse, and checks it left the file alone.
    private func refused(_ fixture: CommandFixture, _ arguments: String...) throws -> CommandRun {
        let before = try Data(contentsOf: fixture.file)
        let run = try fixture.run(arguments)
        #expect(run.status == 2, "\(run.stderr)")
        #expect(try Data(contentsOf: fixture.file) == before, "the refused write changed the file")
        return run
    }

    // MARK: - override

    @Test("override refuses a property typo the way set does")
    func overrideRefusesTypo() throws {
        let fixture = try CommandFixture(fixture: "instances.pen")
        let run = try refused(fixture, "override", fixture.file.path, "Zta01/Lbl01", "contnet=Top", "--as", "ana")
        #expect(run.stderr.contains("did you mean `kind.content`?"), "\(run.stderr)")
    }

    @Test("override refuses a key the node's type has no room for")
    func overrideRefusesForeignKey() throws {
        let fixture = try CommandFixture(fixture: "instances.pen")
        let run = try refused(fixture, "override", fixture.file.path, "Zta01/Lbl01", "layout=horizontal", "--as", "ana")
        #expect(run.stderr.contains("layout is not a property of a text"), "\(run.stderr)")
    }

    // MARK: - vars set --theme

    @Test("vars set refuses an option the axis lacks, with the near option and the flag")
    func varsSetRefusesUnknownOption() throws {
        let fixture = try CommandFixture(fixture: "banking.pen")
        let run = try refused(fixture, "vars", "set", fixture.file.path, "accent=#fff", "--theme", "scheme=nihgt", "--as", "ana")
        #expect(run.stderr.contains("did you mean `night`?"), "\(run.stderr)")
        #expect(run.stderr.contains("--add-option"), "\(run.stderr)")
    }

    @Test("vars set refuses an axis the document lacks, with the near axis")
    func varsSetRefusesUnknownAxis() throws {
        let fixture = try CommandFixture(fixture: "banking.pen")
        let run = try refused(fixture, "vars", "set", fixture.file.path, "accent=#fff", "--theme", "schme=night", "--as", "ana")
        #expect(run.stderr.contains("did you mean `scheme`?"), "\(run.stderr)")
        #expect(run.stderr.contains("--add-option"), "\(run.stderr)")
    }

    @Test("vars set refuses a brand-new axis without the flag, naming it")
    func varsSetRefusesNewAxis() throws {
        let fixture = try CommandFixture(fixture: "banking.pen")
        let run = try refused(fixture, "vars", "set", fixture.file.path, "accent=#fff", "--theme", "mode=dark", "--as", "ana")
        #expect(run.stderr.contains("--add-option"), "\(run.stderr)")
        #expect(!run.stderr.contains("did you mean"), "\(run.stderr)")
    }

    @Test("vars set --add-option creates the option deliberately")
    func varsSetAddsOptionWithFlag() throws {
        let fixture = try CommandFixture(fixture: "banking.pen")
        let run = try fixture.run(
            "vars", "set", fixture.file.path, "accent=#fff", "--theme", "scheme=dusk", "--add-option", "--as", "ana"
        )
        #expect(run.status == 0, "\(run.stderr)")
        // Row shape (leaf 3HsmAU): the axis is an `options  name` row, not an `axis X:` sentence.
        #expect(run.stdoutLines.contains { RowCell.cells(in: $0) == ["day,night,dusk", "scheme"] }, "\(run.stdout)")
    }

    // MARK: - imports set

    @Test("imports set refuses a file that is not there, naming the flag")
    func importsSetRefusesMissingFile() throws {
        let fixture = try CommandFixture(fixture: "imports.pen")
        let run = try refused(fixture, "imports", "set", fixture.file.path, "V", "./nope.pen", "--as", "ana")
        #expect(run.stderr.contains("--allow-missing"), "\(run.stderr)")
        #expect(run.stderr.contains("nope.pen"), "\(run.stderr)")
    }

    @Test("imports set names the near file beside the one that is not there")
    func importsSetNamesNearFile() throws {
        let fixture = try CommandFixture(fixture: "imports.pen")
        try fixture.copy(fixture: "kit.lib.pen")
        let run = try refused(fixture, "imports", "set", fixture.file.path, "V", "./kit.lb.pen", "--as", "ana")
        #expect(run.stderr.contains("did you mean `./kit.lib.pen`?"), "\(run.stderr)")
    }

    @Test("imports set --allow-missing points at a file that is not there yet")
    func importsSetAllowsMissingWithFlag() throws {
        let fixture = try CommandFixture(fixture: "imports.pen")
        let run = try fixture.run("imports", "set", fixture.file.path, "V", "./nope.pen", "--allow-missing", "--as", "ana")
        #expect(run.status == 0, "\(run.stderr)")
        #expect(run.stdout.contains("./nope.pen"), "\(run.stdout)")
    }
}
