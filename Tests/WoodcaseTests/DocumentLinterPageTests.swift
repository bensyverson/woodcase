//
//  DocumentLinterPageTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// What lint says about pages and variants: the keys Pen strips from a page, the pages
/// a whole-document read skips, and a ref this build cannot resolve.
@MainActor
struct DocumentLinterPageTests {
    private func findings(_ pages: String) throws -> [LintFinding] {
        let document = try PenParser.parse(#"{"version":"2.26","children":[\#(pages)]}"#)
        return try DocumentLinter.findings(in: EditableDocument(from: document))
    }

    @Test("A page's unknown keys are named: Pen strips them")
    func pageKeys() throws {
        let found = try findings(#"{"type":"page","id":"p","name":"A","metadata":{"type":"x"},"zzz":1,"children":[]}"#)
        let finding = try #require(found.first { $0.check == .pageKeyStripped })
        #expect(finding.message.contains("metadata"))
        #expect(finding.message.contains("zzz"))
    }

    @Test("Pages that are not linted are named")
    func skippedPages() throws {
        let found = try findings(#"{"type":"page","id":"p","name":"A"},{"type":"page","id":"q","name":"Parts"}"#)
        let finding = try #require(found.first { $0.check == .pagesSkipped })
        #expect(finding.message.contains("Parts"))
        #expect(try !findings(#"{"type":"page","id":"p","name":"A"}"#).contains { $0.check == .pagesSkipped })
    }

    @Test("A ref to a variants set is named")
    func variantRef() throws {
        let found = try findings(#"""
        {"type":"page","id":"p","name":"A","children":[
         {"type":"variants","id":"set01","name":"Chip","reusable":{"size":["s"]},"children":[]},
         {"type":"ref","id":"inst1","name":"Inst","ref":"set01"}]}
        """#)
        let finding = try #require(found.first { $0.check == .variantRefUnresolved })
        #expect(finding.nodeID == "inst1")
        #expect(!found.contains { $0.check == .brokenRef })
    }
}
