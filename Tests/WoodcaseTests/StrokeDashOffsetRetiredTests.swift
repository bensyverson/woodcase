//
//  StrokeDashOffsetRetiredTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// `metadata.woodcase.strokeDashOffset` is retired (leaf QeGWPo): Pen's schema has no dash
/// offset, so Woodcase draws, writes and offers none. A file that still holds one keeps it
/// as an unknown woodcase key, lint says it is ignored, and a write of one is refused.
@MainActor
struct StrokeDashOffsetRetiredTests {
    private static let board = """
    {"version": "2.26", "children": [
      {"type": "frame", "id": "Brd01", "name": "Board", "x": 0, "y": 0, "width": 400, "height": 200,
       "layout": "none", "children": [
        {"type": "ellipse", "id": "Ell01", "name": "Dot", "width": 100, "height": 60, "stroke": "#000000",
         "strokeWidth": 2, "strokeDash": [8, 4],
         "metadata": {"type": "woodcase", "woodcase": {"strokeDashOffset": 2.5, "futureKey": [1, "a"]}}}
      ]}
    ]}
    """

    private func woodcaseKeys(_ data: Data) throws -> [String: AnyCodable] {
        let document = try PenParser.parse(data)
        let node = try #require(document.allPageChildren.first?.kind.inlineChildren.first)
        guard case let .dictionary(keys)? = node.common.metadata?.extensions[PenMetadata.woodcaseNamespace] else {
            Issue.record("no woodcase namespace")
            return [:]
        }
        return keys
    }

    @Test("A held offset survives a parse and a file write untouched, beside other unknown keys")
    func roundTrip() throws {
        let written = try PenParser.encodeForFile(PenParser.parse(Self.board))
        let keys = try woodcaseKeys(written)
        #expect(keys["strokeDashOffset"] == .double(2.5))
        #expect(keys["futureKey"] == .array([.int(1), .string("a")]))
        #expect(String(decoding: written, as: UTF8.self).contains("\"strokeDashOffset\""))
    }

    @Test("An offset the file holds draws nothing: the node's dash is its lengths")
    func offsetIsNotRead() throws {
        let document = try PenParser.parse(Self.board)
        let node = try #require(document.allPageChildren.first?.kind.inlineChildren.first)
        #expect(node.strokeDash?.lengths == [8, 4])
    }

    @Test("Lint names a held offset as ignored, since Pen has none")
    func lintNamesIt() throws {
        let document = try EditableDocument(from: PenParser.parse(Self.board))
        let found = try DocumentLinter.findings(in: document).filter { $0.check == .strokeDashIgnored }
        let finding = try #require(found.first)
        #expect(finding.message.contains("strokeDashOffset"), "\(finding.message)")
        #expect(finding.message.contains("ignored"), "\(finding.message)")
        #expect(finding.message.contains("Pen has no dash offset"), "\(finding.message)")
    }

    @Test("A write of kind.strokeDashOffset is refused plainly, with no suggestion", arguments: [AnyCodable.int(2), .null])
    func writeRefused(value: AnyCodable) throws {
        let document = try EditableDocument(from: PenParser.parse(Self.board))
        let refusal = try #require(PlannerFixture.refusal(
            .set(["kind.strokeDashOffset": value]), at: "Board/Dot", in: document
        ))
        #expect(refusal.property == "kind.strokeDashOffset")
        #expect(refusal.message.contains("Pen has no dash offset"), "\(refusal.message)")
        #expect(refusal.suggestion == nil, "\(String(describing: refusal.suggestion))")
    }

    @Test("The held key can still be cleared through its storage path")
    func clearable() throws {
        let document = try EditableDocument(from: PenParser.parse(Self.board))
        let refusal = PlannerFixture.refusal(
            .set(["common.metadata.woodcase.strokeDashOffset": .null]), at: "Board/Dot", in: document
        )
        #expect(refusal == nil, "\(String(describing: refusal))")
    }
}
