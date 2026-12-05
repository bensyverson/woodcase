//
//  DocumentLinterNestedOverrideTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// `codegen-unmapped-override` agrees with codegen about an ID-path override: one that
/// changes nothing in the nested component is no finding, one that changes it and no prop
/// carries is.
@MainActor
struct DocumentLinterNestedOverrideTests {
    private static func findings() throws -> [LintFinding] {
        let url = SwiftUIFixtures.directory.appendingPathComponent("codegen-forwarding-props.pen")
        let document = try EditableDocument(from: PenParser.parse(contentsOf: url))
        return try DocumentLinter.findings(in: document).filter { $0.check.rawValue == "codegen-unmapped-override" }
    }

    @Test("An override that changes nothing in the nested component is no finding")
    func noOpIsClean() throws {
        let found = try Self.findings()
        for id in ["Quiet1", "Same2", "Plain1", "Same1", "Over1", "Deep1", "Shelf1"] {
            #expect(!found.contains { $0.nodeID == id }, "\(id)")
        }
    }

    @Test("An override that changes a nested node no prop carries is a finding")
    func changeIsReported() throws {
        let hinted = try #require(Self.findings().first { $0.nodeID == "Hint1" })
        #expect(hinted.message.contains("Buy01/Nte01"))
        #expect(hinted.message.contains("ActionButton"))
    }
}
