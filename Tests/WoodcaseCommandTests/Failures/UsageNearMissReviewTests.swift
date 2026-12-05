//
//  UsageNearMissReviewTests.swift
//  WoodcaseCommandTests
//

import Testing
@testable import WoodcaseCommandCore

/// A near miss must not name a verb that merely sits one letter away from a word the
/// caller meant as something else.
@Suite("Usage near misses: wrong verbs")
struct UsageNearMissReviewTests {
    @Test("ls and list at the top level are not mistaken for js and lint")
    func listingWordsAreNotNearVerbs() {
        #expect(UsageNearMiss.subcommandMessage(for: ["ls", "x.pen"]) == nil)
        #expect(UsageNearMiss.subcommandMessage(for: ["list", "x.pen"]) == nil)
    }

    @Test("ls under a group that has list still names list")
    func lsUnderGroup() {
        #expect(
            UsageNearMiss.subcommandMessage(for: ["vars", "ls", "f.pen"])
                == "ls is not a vars subcommand; did you mean `list`? Run `woodcase vars list f.pen`."
        )
    }
}
