//
//  ForwardingPropsLintEdgeCaseTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// `codegen-unmapped-override` agrees with SwiftUI's judgment of an override keyed into a
/// nested instance: it reports exactly the instances SwiftUI inlines for such a key.
@MainActor
struct ForwardingPropsLintEdgeCaseTests {
    private typealias Documents = ForwardingPropsEdgeCaseDocuments

    /// Whether SwiftUI inlines the page's Card instance, and whether the lint reports it.
    private static func verdicts(_ json: String) throws -> (inlined: Bool, linted: Bool) {
        let screen = try Documents.content(Documents.swiftUI(json), "Pages/Screen.swift")
        let linted = try Documents.findings(json).contains { $0.check.rawValue == "codegen-unmapped-override" }
        return (screen.contains("woodcase: inlined from Card"), linted)
    }

    @Test("A forwarded key that also changes a property no prop carries is a finding")
    func forwardedKeyWithUncarriedProperty() throws {
        let verdicts = try Self.verdicts(Documents.card(
            buy: #"{"Lbl01": {"content": "Add"}}"#, instance: #"{"Buy01/Lbl01": {"content": "Buy", "fontSize": 30}}"#
        ))
        #expect(verdicts.inlined)
        #expect(verdicts.linted)
    }

    @Test("A forwarded key whose other properties change nothing is no finding")
    func forwardedKeyWithNoOpProperty() throws {
        let verdicts = try Self.verdicts(Documents.card(
            buy: #"{"Lbl01": {"content": "Add"}}"#, instance: #"{"Buy01/Lbl01": {"content": "Buy", "fontSize": 16}}"#
        ))
        #expect(!verdicts.inlined)
        #expect(!verdicts.linted)
    }

    @Test("A whole-node replacement inside a nested instance is a finding")
    func nestedReplacement() throws {
        let verdicts = try Self.verdicts(Documents.card(
            buy: #"{"Lbl01": {"content": "Add"}}"#,
            instance: #"{"Buy01/Lbl01": {"id": "Lbl01", "type": "text", "content": "New", "fontFamily": "Inter", "fontSize": 16}}"#
        ))
        #expect(verdicts.inlined)
        #expect(verdicts.linted)
    }
}
