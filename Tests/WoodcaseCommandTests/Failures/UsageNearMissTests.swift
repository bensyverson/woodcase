//
//  UsageNearMissTests.swift
//  WoodcaseCommandTests
//

import Foundation
import Testing
@testable import WoodcaseCommandCore

/// A verb, subcommand or enumerated option value that is a typo away from a real one
/// names the real one, instead of "2 unexpected arguments" and the wrong usage.
@Suite("Usage near misses")
struct UsageNearMissTests {
    // MARK: - Subcommands

    @Test("A misspelled verb names the near verb and the repaired command")
    func misspelledVerb() {
        let message = UsageNearMiss.subcommandMessage(for: ["tre", "x.pen"])
        #expect(message == "tre is not a woodcase verb; did you mean `tree`? Run `woodcase tree x.pen`.")
    }

    @Test("A misspelled subcommand names the near one under its verb")
    func misspelledSubcommand() {
        let message = UsageNearMiss.subcommandMessage(for: ["vars", "sett", "f.pen", "a=1"])
        #expect(message == "sett is not a vars subcommand; did you mean `set`? Run `woodcase vars set f.pen a=1`.")
    }

    @Test("remove under a verb whose subcommand is rm names rm")
    func removeIsRm() {
        #expect(
            UsageNearMiss.subcommandMessage(for: ["vars", "remove", "f.pen", "ink"])
                == "remove is not a vars subcommand; did you mean `rm`? Run `woodcase vars rm f.pen ink`."
        )
        #expect(
            UsageNearMiss.subcommandMessage(for: ["imports", "remove", "f.pen", "Lib"])
                == "remove is not an imports subcommand; did you mean `rm`? Run `woodcase imports rm f.pen Lib`."
        )
        #expect(
            UsageNearMiss.subcommandMessage(for: ["remove", "f.pen", "Card"])
                == "remove is not a woodcase verb; did you mean `rm`? Run `woodcase rm f.pen Card`."
        )
    }

    @Test("A pages subcommand is named under pages")
    func pagesSubcommand() {
        let message = UsageNearMiss.subcommandMessage(for: ["pages", "ad", "f.pen", "Home"])
        #expect(message == "ad is not a pages subcommand; did you mean `add`? Run `woodcase pages add f.pen Home`.")
    }

    @Test("A real subcommand, a file, a path and a stranger get no suggestion")
    func noSuggestion() {
        #expect(UsageNearMiss.subcommandMessage(for: ["vars", "list", "f.pen", "x"]) == nil)
        #expect(UsageNearMiss.subcommandMessage(for: ["vars", "f.pen", "x"]) == nil)
        #expect(UsageNearMiss.subcommandMessage(for: ["vars", "./set", "x"]) == nil)
        #expect(UsageNearMiss.subcommandMessage(for: ["vars", "banking", "x"]) == nil)
        #expect(UsageNearMiss.subcommandMessage(for: ["zzzzzz", "x.pen"]) == nil)
        #expect(UsageNearMiss.subcommandMessage(for: []) == nil)
    }

    // MARK: - Enumerated values

    @Test("A mistyped enumerated value names the near value")
    func enumValue() {
        let parser = """
        Error: The value 'eror' is invalid for '--severity <severity>'. Please provide one of 'notice', 'warning' or 'error'.
        """
        #expect(
            UsageNearMiss.valueMessage(in: parser)
                == "eror is not a --severity value; did you mean `error`? Run again with `--severity error`."
        )
    }

    @Test("An enumerated value near nothing gets no suggestion")
    func enumValueFar() {
        let parser = "The value 'qqqqqq' is invalid for '--type <type>'. Please provide one of 'boolean', 'color', 'number' or 'string'."
        #expect(UsageNearMiss.valueMessage(in: parser) == nil)
    }

    @Test("Another parser sentence gets no value suggestion")
    func otherSentence() {
        #expect(UsageNearMiss.valueMessage(in: "Unknown option '--check'.") == nil)
    }

    // MARK: - The binary

    @Test("vars remove names rm at exit 2, not the usage of vars list")
    func binaryVarsRemove() throws {
        let fixture = try CommandFixture(fixture: "parser-variables.pen")
        let run = try fixture.run("vars", "remove", fixture.file.path, "ink")
        #expect(run.status == 2)
        #expect(run.stderr.contains("did you mean `rm`"), "\(run.stderr)")
        #expect(!run.stderr.contains("unexpected arguments"), "\(run.stderr)")
    }

    @Test("woodcase tre names tree")
    func binaryTre() throws {
        let fixture = try CommandFixture(fixture: "parser-variables.pen")
        let run = try fixture.run("tre", fixture.file.path)
        #expect(run.status == 2)
        #expect(run.stderr.contains("did you mean `tree`"), "\(run.stderr)")
    }

    @Test("A mistyped --severity value names the near one and keeps the parser's list")
    func binarySeverity() throws {
        let fixture = try CommandFixture(fixture: "parser-variables.pen")
        let run = try fixture.run("lint", fixture.file.path, "--severity", "eror")
        #expect(run.status == 2)
        #expect(run.stderr.hasPrefix("eror is not a --severity value; did you mean `error`?"), "\(run.stderr)")
        #expect(run.stderr.contains("Please provide one of"), "\(run.stderr)")
    }
}
