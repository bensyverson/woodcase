//
//  DocumentLinterSlotOverrideKeyTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// `override-target-not-found` judges a key by the rule Pen applies it by.
///
/// Every key in the override-key fixtures that Pen keeps on re-save names a node Pen
/// draws the override on, so lint must accept it; every key Pen drops draws nothing and
/// is lost on a save, so lint must report it — the same answer ``PenRefExpander`` acts on.
@MainActor
struct DocumentLinterSlotOverrideKeyTests {
    private func findings(in fixture: String) throws -> [LintFinding] {
        let document = try SlotOverrideKeyCases.document("\(fixture).pen")
        return try DocumentLinter.findings(in: EditableDocument(from: document))
            .filter { $0.check == .overrideTargetNotFound }
    }

    @Test("Lint reports exactly the keys Pen drops", arguments: SlotOverrideKeyCases.fixtures)
    func findingsAreThePenDroppedKeys(fixture: String) throws {
        let expected = try SlotOverrideKeyCases.cases(in: fixture).flatMap { instance in
            instance.dropped.map { "\(instance.instance) \($0)" }
        }

        let findings = try findings(in: fixture)
        let reported = findings.map { finding in
            let key = finding.message.split(separator: "`").dropFirst().first.map(String.init) ?? ""
            return "\(finding.nodeID ?? "") \(key)"
        }

        #expect(!expected.isEmpty)
        #expect(reported.sorted() == expected.sorted(), "\(LintFormatter.text(findings))")
    }

    @Test("A key Pen spells differently is answered with Pen's spelling")
    func namesPensSpelling() throws {
        let found = try findings(in: SlotOverrideKeysSnapshotTests.fixture)
        let message = try #require(found.first { $0.nodeID == "To001" }).message

        #expect(message.contains("`Ins0A/Inj1`"), "\(message)")
        #expect(message.contains("keeps that node only under `Inj1`"), "\(message)")
        #expect(message.contains("deletes"), "\(message)")
        #expect(message.contains("woodcase override"), "\(message)")
    }
}
