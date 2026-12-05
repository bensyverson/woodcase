//
//  NearMissTests.swift
//  WoodcaseTests
//

import Testing
@testable import Woodcase

/// The shared near-miss helper: what counts as one typo away, and how candidates rank.
@Suite("Near misses")
struct NearMissTests {
    @Test("Distance counts insertions, deletions, substitutions and a swap of neighbors as one each")
    func distance() {
        #expect(NearMiss.distance("header", "header") == 0)
        #expect(NearMiss.distance("headr", "header") == 1)
        #expect(NearMiss.distance("heaaader", "header") == 2)
        #expect(NearMiss.distance("contnet", "content") == 1)
        #expect(NearMiss.distance("kitten", "sitting") == 3)
        #expect(NearMiss.distance("", "abc") == 3)
    }

    @Test("Distance ignores case")
    func distanceIgnoresCase() {
        #expect(NearMiss.distance("HEADER", "header") == 0)
    }

    @Test("Distance counts characters, not bytes")
    func distanceCountsCharacters() {
        #expect(NearMiss.distance("café", "cafe") == 1)
    }

    @Test("A longer word allows more typos, and a short one only one")
    func threshold() {
        #expect(NearMiss.threshold(forLength: 2) == 1)
        #expect(NearMiss.threshold(forLength: 4) == 1)
        #expect(NearMiss.threshold(forLength: 7) == 2)
        #expect(NearMiss.threshold(forLength: 12) == 3)
        #expect(NearMiss.threshold(forLength: 40) == 3)
    }

    @Test("The nearest candidates are the ones within the threshold, nearest first")
    func nearest() {
        let names = ["Header", "Body", "Footer", "Heading", "Hero"]
        #expect(NearMiss.nearest(to: "headr", among: names) == ["Header"])
        #expect(NearMiss.nearest(to: "Hedaer", among: names) == ["Header"])
        #expect(NearMiss.nearest(to: "Heder", among: names) == ["Header"])
        #expect(NearMiss.nearest(to: "zzzzzz", among: names).isEmpty)
    }

    @Test("An exact spelling is not a miss")
    func exactIsNotAMiss() {
        #expect(NearMiss.nearest(to: "Header", among: ["Header", "Headers"]) == ["Headers"])
    }

    @Test("A word of one or two letters is never matched to a stranger")
    func shortWords() {
        #expect(NearMiss.nearest(to: "x", among: ["y", "z"]).isEmpty)
        #expect(NearMiss.nearest(to: "ls", among: ["rm", "set"]).isEmpty)
    }

    @Test("Ties break alphabetically, duplicates collapse and the answer is capped")
    func ordering() {
        let candidates = ["cat", "bat", "bat", "hat", "mat", "rat"]
        #expect(NearMiss.nearest(to: "pat", among: candidates, limit: 3) == ["bat", "cat", "hat"])
    }

    @Test("A property path is matched whole, and by its last segment")
    func paths() {
        let paths = ["common.name", "kind.content", "kind.fill", "kind.fontSize", "common.enabled"]
        #expect(NearMiss.nearestPaths(to: "kind.contnet", among: paths) == ["kind.content"])
        #expect(NearMiss.nearestPaths(to: "content", among: paths) == ["kind.content"])
        #expect(NearMiss.nearestPaths(to: "contnet", among: paths) == ["kind.content"])
        #expect(NearMiss.nearestPaths(to: "fontsize", among: paths) == ["kind.fontSize"])
        #expect(NearMiss.nearestPaths(to: "qqqqqq", among: paths).isEmpty)
    }

    @Test("Only the nearest tier of paths is offered")
    func nearestTierOnly() {
        let paths = ["kind.content", "common.context"]
        #expect(NearMiss.nearestPaths(to: "kind.contnet", among: paths) == ["kind.content"])
    }

    @Test("A path that is itself accepted is not offered back")
    func exactPathIsNotOffered() {
        #expect(NearMiss.nearestPaths(to: "kind.content", among: ["kind.content"]).isEmpty)
    }
}
