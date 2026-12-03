//
//  PageMergeFixture.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Small multi-page builders for the page merge tests.
@MainActor
enum PageMergeFixture {
    /// A page holding `nodes`.
    static func page(_ id: String, _ nodes: [String] = [], name: String? = nil, extras: String = "") -> String {
        let members = extras.isEmpty ? "" : ",\(extras)"
        return #"{"type":"page","id":"\#(id)","name":"\#(name ?? id)"\#(members),"children":[\#(nodes.joined(separator: ","))]}"#
    }

    /// A document of `pages`.
    static func document(_ pages: String...) throws -> EditableDocument {
        try EditableDocument(from: PenParser.parse(#"{"version":"2.26","children":[\#(pages.joined(separator: ","))]}"#))
    }

    /// A rectangle.
    static func rect(_ id: String, _ members: String = "") -> String {
        MergeFixture.rect(id, members)
    }

    /// A frame holding `children`.
    static func frame(_ id: String, _ children: [String] = [], _ members: String = "") -> String {
        MergeFixture.frame(id, children.joined(separator: ","), members)
    }

    /// A reusable frame holding `children`.
    static func component(_ id: String, _ children: [String] = []) -> String {
        frame(id, children, #""reusable":true"#)
    }

    /// An instance of `component`.
    static func ref(_ id: String, _ component: String) -> String {
        #"{"type":"ref","id":"\#(id)","ref":"\#(component)"}"#
    }

    /// Merges, and applies the operations to a copy of ours, as a session does.
    static func merge(
        _ base: EditableDocument, _ ours: EditableDocument, _ theirs: EditableDocument,
        sourceLocation: SourceLocation = #_sourceLocation
    ) -> (merged: EditableDocument, result: MergeResult) {
        let result = DocumentMerge.merge(base: base, ours: ours, theirs: theirs)
        let merged = EditableDocument(from: ours.materialize())
        for operation in result.operations {
            do {
                try merged.allowingComponentLoops { try merged.apply(operation) }
            } catch {
                Issue.record("refused: \(error)\n\(operation)", sourceLocation: sourceLocation)
                break
            }
        }
        return (merged, result)
    }

    /// Each page as `id: board board`, in order.
    static func layout(_ document: EditableDocument) -> [String] {
        document.pages.map { "\($0.id): \($0.rootIDs.joined(separator: " "))" }
    }
}
