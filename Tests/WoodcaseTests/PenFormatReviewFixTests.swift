//
//  PenFormatReviewFixTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Regressions found reviewing the move to format 2.26, each probed against pen CLI
/// 0.3.22, headless (2026-12-02).
struct PenFormatReviewFixTests {
    private func parse(_ children: String, version: String = "2.26") throws -> PenDocument {
        try PenParser.parse(#"{"version": "\#(version)", "children": [\#(children)]}"#)
    }

    private func override(_ id: String, of ref: String, in document: PenDocument) -> [String: AnyCodable]? {
        guard case let .ref(data)? = document.pages[0].children.first(where: { $0.id == ref })?.kind else { return nil }
        return data.descendants?[id]?.properties
    }

    @Test("An address with a user name takes its scheme from the host after the first @, as Pen's does")
    func browserUserInfo() throws {
        let expected = [
            "u@localhost": "http://u@localhost",
            "u:p@127.0.0.1/x": "http://u:p@127.0.0.1/x",
            "u@[::1]": "http://u@[::1]",
            "localhost@example.com": "https://localhost@example.com",
            "example.com/@localhost": "https://example.com/@localhost",
            "a.com?x=@localhost": "https://a.com?x=@localhost",
            "x@y@localhost": "https://x@y@localhost",
        ]
        let browsers = expected.keys.sorted().enumerated()
            .map { #"{"type": "browser", "id": "Bro\#($0.offset)", "url": "\#($0.element)"}"# }
        let document = try parse(browsers.joined(separator: ","), version: "2.21")
        let urls = document.pages[0].children.compactMap { node -> String? in
            guard case let .browser(data) = node.kind else { return nil }
            return data.url
        }
        #expect(urls == expected.keys.sorted().compactMap { expected[$0] })
    }

    @Test("The page made for an older file takes no id a ref's override writes a node with", arguments: [
        #"{"children": [{"type": "rectangle", "id": "page"}]}"#,
        #"{"children": [{"type": "frame", "id": "Box01", "children": [{"type": "rectangle", "id": "page"}]}]}"#,
        #"{"type": "rectangle", "id": "page"}"#,
    ])
    func wrapAvoidsOverrideIDs(override: String) throws {
        let document = try parse(
            #"{"type": "ref", "id": "Ref01", "ref": "Cmp01", "descendants": {"Slot1": \#(override)}}"#, version: "2.21"
        )
        #expect(document.pages.map(\.id) == ["page2"])
    }

    @Test("A tint moved off an override leaves no empty metadata, which the schema refuses", arguments: [
        ##"{"type": "woodcase", "woodcase": {"tint": "#FF0000"}}"##,
        ##"{"woodcase": {"tint": "#FF0000"}}"##,
    ])
    func overrideTintLeavesNoEmptyMetadata(metadata: String) throws {
        let document = try parse(#"""
        {"type": "frame", "id": "Cmp01", "reusable": true, "children": [{"type": "note", "id": "Not01"}]},
        {"type": "ref", "id": "Ref01", "ref": "Cmp01", "descendants": {"Not01": {"metadata": \#(metadata)}}}
        """#)
        #expect(override("Not01", of: "Ref01", in: document) == ["color": .string("#FF0000")])
    }

    @Test("A note's untyped metadata holding only a tint leaves with it")
    func untypedTintMetadata() throws {
        let document = try parse(##"{"type": "note", "id": "Not01", "metadata": {"woodcase": {"tint": "#FF0000"}}}"##)
        #expect(document.pages[0].children.first?.common.metadata == nil)
    }

    @Test("A note an override writes moves its tint to its color too", arguments: [
        #"{"children": [{"type": "frame", "id": "Box01", "children": [NOTE]}]}"#,
        #"{"children": [NOTE]}"#,
        "NOTE",
    ])
    func writtenNoteTint(shape: String) throws {
        let note = ##"{"type": "note", "id": "Not09", "metadata": {"type": "woodcase", "woodcase": {"tint": "#00FF00"}}}"##
        let document = try parse(#"""
        {"type": "ref", "id": "Ref01", "ref": "Cmp01", "descendants": {"Slot1": \#(shape.replacingOccurrences(of: "NOTE", with: note))}}
        """#, version: "2.21")
        let text = try PenParser.encodeToString(document)
        #expect(text.contains(##""color":"#00FF00""##), "\(text)")
        #expect(!text.contains("tint"), "\(text)")
        #expect(!text.contains("metadata"), "\(text)")
    }
}
