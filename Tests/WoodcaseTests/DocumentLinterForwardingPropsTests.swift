//
//  DocumentLinterForwardingPropsTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// `codegen-prop-path` resolves a path through a nested instance by the analyzer's rule,
/// and says how to fix one that reaches a node with no inner prop to forward to.
@MainActor
struct DocumentLinterForwardingPropsTests {
    private static func findings() throws -> [LintFinding] {
        let url = SwiftUIFixtures.directory.appendingPathComponent("codegen-forwarding-props.pen")
        let document = try EditableDocument(from: PenParser.parse(contentsOf: url))
        return try DocumentLinter.findings(in: document).filter { $0.check.rawValue == "codegen-prop-path" }
    }

    @Test("Paths through refs to nodes with an inner prop are clean")
    func forwardingPathsAreClean() throws {
        let found = try Self.findings()
        for name in ["buttonLabel", "buttonTint", "panelLabel", "tagLabel"] {
            #expect(!found.contains { $0.message.contains("`\(name)`") }, "\(name)")
        }
    }

    @Test("A path to a nested node with no inner prop names the remedy: declare the prop on the inner component")
    func missingInnerPropNamesRemedy() throws {
        let hint = try #require(Self.findings().first { $0.message.contains("`buttonNote`") })
        #expect(hint.nodeID == "Crd01")
        #expect(hint.message.contains("ActionButton"))
        #expect(hint.message.contains("declare"))
        #expect(hint.message.contains("Nte01"))
    }

    @Test("A path through a ref that names nothing in the nested component is still unresolved")
    func nothingThere() throws {
        let url = SwiftUIFixtures.directory.appendingPathComponent("codegen-forwarding-props.pen")
        let source = try String(contentsOf: url, encoding: .utf8)
            .replacingOccurrences(of: "\"buttonNote\": \"Buy/Note\"", with: "\"buttonNote\": \"Buy/Note\", \"ghost\": \"Buy/Nope\"")
        let document = try EditableDocument(from: PenParser.parse(Data(source.utf8)))
        let ghost = try #require(DocumentLinter.findings(in: document).first { $0.message.contains("`ghost`") })
        #expect(ghost.message.contains("no descendant"))
    }
}
