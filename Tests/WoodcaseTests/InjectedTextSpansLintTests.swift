//
//  InjectedTextSpansLintTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Lint reads an instance's stored key as Pen's key, not as the node's expansion path:
/// the two differ for content a component writes into a slot.
@MainActor
struct InjectedTextSpansLintTests {
    private static let words = "Make this bold"

    private static let spans = PenTextSpans(text: words, runs: [PenTextRun(start: 10, end: 14, fontWeight: 700)])

    private func document(descendants: String = "{}") throws -> EditableDocument {
        let json = """
        {"version": "2.21", "children": [
          {"id": "Slot1", "type": "frame", "reusable": true, "width": 90, "height": 35, "layout": "none", "children": [
            {"id": "Hole1", "name": "Hole1", "type": "frame", "slot": [], "width": 90, "height": 35, "layout": "none"}]},
          {"id": "Scr01", "type": "frame", "reusable": true, "width": 100, "height": 40, "layout": "none", "children": [
            {"id": "Ins0A", "name": "Ins0A", "type": "ref", "ref": "Slot1", "descendants": {"Hole1": {"children": [
              {"id": "Txt", "name": "Words", "type": "text", "content": "\(Self.words)", "fontFamily": "Inter", "fontSize": 12}]}}}]},
          {"id": "Use", "name": "Use", "type": "ref", "ref": "Scr01", "descendants": \(descendants)}
        ]}
        """
        return try EditableDocument(from: PenParser.parse(Data(json.utf8)))
    }

    private static let target = ResolvedNodeAddress.instanceDescendant(refID: "Use", descendantKey: "Ins0A/Txt")

    private func apply(_ properties: [String: AnyCodable], to document: EditableDocument) throws {
        for operation in try EditPlanner.plan(.override(properties), at: Self.target, in: document).operations {
            try document.apply(operation)
        }
    }

    private func staleDocument() throws -> EditableDocument {
        let document = try document()
        try apply([PenMetadata.WoodcaseKey.spans.propertyPath: Self.spans.metadataValue], to: document)
        try apply(["content": "Other words"], to: document)
        return document
    }

    @Test("Spans on injected content that a content override left stale are reported")
    func lintReportsStaleSpans() throws {
        let stale = try DocumentLinter.findings(in: staleDocument()).filter { $0.check == .spansStale }

        #expect(stale.map(\.nodeID) == ["Use/Ins0A/Txt"])
        #expect(stale.first?.path?.hasSuffix("Words") == true, "\(stale.first?.path ?? "")")
        #expect(stale.first?.message.contains("Use/Ins0A/Txt --unset") == true, "\(stale.first?.message ?? "")")
    }

    @Test("The write's own warning finds them, addressed by expansion path or by Pen's key", arguments: ["Ins0A/Txt", "Txt"])
    func writeFindsStaleSpans(key: String) throws {
        let finding = try DocumentLinter.spansStaleFinding(instance: "Use", descendantKey: key, in: staleDocument())

        #expect(finding?.nodeID == "Use/Ins0A/Txt")
    }

    @Test("A property path stored under injected content's key is named by the node it reaches")
    func unreadKeyNamesTheNode() throws {
        let document = try document(descendants: #"{"Txt": {"kind.content": "x"}}"#)

        let finding = try #require(DocumentLinter.findings(in: document).first { $0.check == .overrideKeyUnread })

        #expect(finding.message.contains("Words"), "\(finding.message)")
        #expect(finding.message.contains("Use/Ins0A/Txt content=<value>"), "\(finding.message)")
    }
}
