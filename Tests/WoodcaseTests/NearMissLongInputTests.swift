//
//  NearMissLongInputTests.swift
//  WoodcaseTests
//

import Testing
@testable import Woodcase

/// A long typed word must not cost an edit distance against every name in a big document.
@Suite("Near misses: long input")
struct NearMissLongInputTests {
    @Test("A word far longer than any candidate is skipped by length before any distance is computed")
    func longWordIsCheap() {
        let word = String(repeating: "Node number 5 with ", count: 2000)
        let candidates = (0 ..< 20000).map { "Node number \($0) with a moderately long name" }
        let start = ContinuousClock.now
        #expect(NearMiss.nearest(to: word, among: candidates).isEmpty)
        #expect(ContinuousClock.now - start < .seconds(2))
    }

    @Test("A long word near a long candidate is still found")
    func longNearWord() {
        let base = String(repeating: "abcdefghij", count: 60)
        let typo = String(base.dropLast()) + "x"
        #expect(NearMiss.nearest(to: typo, among: [base, "zzz"]) == [base])
        #expect(NearMiss.distance(typo, base) == 1)
    }

    @Test("Bounded distance agrees with the full one within the bound")
    func boundedAgrees() {
        #expect(NearMiss.distance("contnet", "content") == 1)
        #expect(NearMiss.distance("kitten", "sitting") > 2)
        #expect(NearMiss.distance("abc", "abcdefgh") > 2)
    }

    @Test("The banded distance equals the full one for every pair within the bound")
    func bandedMatchesFull() {
        let words = ["", "a", "ab", "ba", "abc", "acb", "cab", "kitten", "sitting", "contnet", "content", "header", "headr", "heaaader"]
        for first in words {
            for second in words {
                let full = NearMiss.distance(first, second)
                for limit in 0 ... 4 {
                    let banded = NearMiss.distance(Array(first), Array(second), limit: limit)
                    #expect(full <= limit ? banded == full : banded > limit, "\(first) \(second) \(limit)")
                }
            }
        }
    }
}
