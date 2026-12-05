//
//  PenFormat221Tests.swift
//  WoodcaseTests
//

import Foundation
import Testing
import Woodcase

/// Covers format 2.21, which Pen 1.2.16 writes: a 2.21 file reads with no newer-version
/// notice, and a 2.20 file still reads and is written back in the model's version with
/// nothing on its nodes rewritten, as Pen 1.2.16 did. 2.21 only adds the shader effect.
struct PenFormat221Tests {
    // MARK: - Helpers

    private func document(version: String, children: String) -> Data {
        Data(#"{"version":"\#(version)","children":\#(children)}"#.utf8)
    }

    /// A rectangle with an inner shadow and an image fill with an explicit 2.20 mode.
    private let shadowAndImage = #"""
    [{"id":"R1","type":"rectangle","width":10,"height":10,
      "fill":{"type":"image","url":"./a.png","mode":"contain"},
      "effect":{"type":"shadow","shadowType":"inner","color":"#000000","blur":4}}]
    """#

    // MARK: - The version

    @Test("2.20 and 2.21 are versions Pen has been seen to write")
    func versionsAreObserved() {
        #expect(PenFormatVersion.observedModern.contains(PenFormatVersion(major: 2, minor: 21)))
        #expect(PenFormatVersion.observedModern.contains(PenFormatVersion(major: 2, minor: 20)))
    }

    @Test("A 2.21 file reads with no newer-version notice and takes the model's version")
    func format221ReadsQuietly() throws {
        let diagnostics = PenDiagnosticCollector()
        let doc = try PenParser.parse(document(version: "2.21", children: shadowAndImage), diagnostics: diagnostics)
        #expect(doc.version == PenDocument.currentFormatVersion)
        #expect(doc.formatRelation == .current)
        #expect(diagnostics.diagnostics.isEmpty, "\(diagnostics.diagnostics)")
    }

    // MARK: - A 2.20 file

    @Test("A 2.20 file reads silently, only its version restamped, and reports the model's version")
    func format220ReadsSilently() throws {
        let diagnostics = PenDiagnosticCollector()
        let doc = try PenParser.parse(document(version: "2.20", children: shadowAndImage), diagnostics: diagnostics)
        #expect(doc.version == PenDocument.currentFormatVersion)
        #expect(diagnostics.diagnostics.isEmpty, "\(diagnostics.diagnostics)")
        // The later rules find nothing to rewrite here.
        let rules = PenLegacyMigrator.rules(upgrading: PenFormatVersion(major: 2, minor: 20))
        #expect(!rules.contains { $0 is PenImageModeMigrationRule })
    }

    @Test("A 2.20 file is written back in the model's version with its nodes unchanged")
    func format220WritesCurrent() throws {
        let original = document(version: "2.20", children: shadowAndImage)
        let outcome = try PenFileMigrator.migrate(original)
        #expect(!outcome.wasAlreadyCurrent)
        #expect(outcome.writtenVersion == PenDocument.currentFormatVersion)
        let before = try PenParser.parse(original)
        let after = try PenParser.parse(outcome.data)
        #expect(after.pages[0].children == before.pages[0].children)
    }
}
