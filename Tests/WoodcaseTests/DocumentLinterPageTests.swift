//
//  DocumentLinterPageTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// What lint says about pages: the keys Pen strips from one.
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
}
