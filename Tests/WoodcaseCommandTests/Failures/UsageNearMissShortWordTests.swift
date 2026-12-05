//
//  UsageNearMissShortWordTests.swift
//  WoodcaseCommandTests
//

import Testing
@testable import WoodcaseCommandCore

/// A short word gets a near miss too: one that is a typo of a synonym, and one that
/// begins exactly one accepted word (issue f3Jdbd).
@Suite("Usage near misses: short words")
struct UsageNearMissShortWordTests {
    @Test("A typo of a synonym names the verb the synonym stands for")
    func synonymTypo() {
        #expect(
            UsageNearMiss.subcommandMessage(for: ["pages", "remov", "f.pen", "Home"])
                == "remov is not a pages subcommand; did you mean `rm`? Run `woodcase pages rm f.pen Home`."
        )
    }

    @Test("A value that begins exactly one accepted value names it")
    func valuePrefix() {
        let parser = """
        Error: The value 'warn' is invalid for '--severity <severity>'. Please provide one of 'notice', 'warning' or 'error'.
        """
        #expect(
            UsageNearMiss.valueMessage(in: parser)
                == "warn is not a --severity value; did you mean `warning`? Run again with `--severity warning`."
        )
    }
}
