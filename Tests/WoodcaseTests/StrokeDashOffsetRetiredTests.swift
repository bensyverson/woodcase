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

    private static let storagePath = "common.metadata.woodcase.strokeDashOffset"

    @Test("A write of the retired key by its storage path is refused with the kind path's message")
    func storagePathRefused() throws {
        let document = try EditableDocument(from: PenParser.parse(Self.board))
        let refusal = try #require(PlannerFixture.refusal(
            .set([Self.storagePath: .int(2)]), at: "Board/Dot", in: document
        ))
        #expect(refusal.message.contains("Pen has no dash offset"), "\(refusal.message)")
        #expect(refusal.suggestion == nil, "\(String(describing: refusal.suggestion))")
    }

    @Test("A write of the retired key inside a metadata object is refused too")
    func objectFormRefused() throws {
        let document = try EditableDocument(from: PenParser.parse(Self.board))
        let woodcase: AnyCodable = .dictionary(["strokeDashOffset": .int(2)])
        for properties in [
            ["common.metadata.woodcase": woodcase],
            ["common.metadata": .dictionary(["type": .string("woodcase"), "woodcase": woodcase])],
        ] as [[String: AnyCodable]] {
            let refusal = PlannerFixture.refusal(.set(properties), at: "Board/Dot", in: document)
            #expect(refusal?.message.contains("Pen has no dash offset") == true, "\(String(describing: refusal))")
        }
    }

    private static let withInstance = """
    {"version": "2.26", "children": [
      {"type": "frame", "id": "Cmp01", "name": "Comp", "reusable": true, "width": 100, "height": 50,
       "layout": "none", "children": [
        {"type": "rectangle", "id": "Lbl01", "name": "Label", "width": 20, "height": 20}
      ]},
      {"type": "frame", "id": "Brd01", "name": "Board", "x": 0, "y": 0, "width": 400, "height": 200,
       "layout": "none", "children": [
        {"type": "ref", "id": "Ins01", "name": "Inst", "ref": "Cmp01"}
      ]}
    ]}
    """

    @Test("An override of the retired key, on an instance or inside one, is refused; clearing it is not")
    func overrideRefused() throws {
        let document = try EditableDocument(from: PenParser.parse(Self.withInstance))
        for address in ["Board/Inst", "Board/Inst/Label"] {
            let refusal = PlannerFixture.refusal(
                .override([Self.storagePath: .int(2)], unset: []), at: address, in: document
            )
            #expect(refusal?.message.contains("Pen has no dash offset") == true, "\(address): \(String(describing: refusal))")
            let kind = PlannerFixture.refusal(
                .override(["kind.strokeDashOffset": .int(2)], unset: []), at: address, in: document
            )
            #expect(kind?.message.contains("Pen has no dash offset") == true, "\(address): \(String(describing: kind))")
            let cleared = PlannerFixture.refusal(
                .override([Self.storagePath: .null], unset: []), at: address, in: document
            )
            #expect(cleared?.message.contains("Pen has no dash offset") != true, "\(address): \(String(describing: cleared))")
        }
    }

    @Test("A set inside an instance of the retired key is refused by the same message, not redirected to an override")
    func setInsideInstanceRefused() throws {
        let document = try EditableDocument(from: PenParser.parse(Self.withInstance))
        let refusal = PlannerFixture.refusal(.set([Self.storagePath: .int(2)]), at: "Board/Inst/Label", in: document)
        #expect(refusal?.message.contains("Pen has no dash offset") == true, "\(String(describing: refusal))")
    }

    @Test("A metadata write that carries the held offset unchanged passes; a changed or new one is refused")
    func unchangedOffsetPasses() throws {
        let document = try EditableDocument(from: PenParser.parse(Self.board))
        func metadata(offset: Double) -> [String: AnyCodable] {
            ["common.metadata": .dictionary([
                "type": .string("woodcase"),
                "woodcase": .dictionary(["strokeDashOffset": .double(offset), "futureKey": .array([.int(1), .string("a")])]),
            ])]
        }
        let same = PlannerFixture.refusal(.set(metadata(offset: 2.5)), at: "Board/Dot", in: document)
        #expect(same == nil, "\(String(describing: same))")
        let samePath = PlannerFixture.refusal(.set([Self.storagePath: .double(2.5)]), at: "Board/Dot", in: document)
        #expect(samePath == nil, "\(String(describing: samePath))")
        let sameObject = PlannerFixture.refusal(
            .set(["common.metadata.woodcase": .dictionary(["strokeDashOffset": .double(2.5)])]), at: "Board/Dot", in: document
        )
        #expect(sameObject == nil, "\(String(describing: sameObject))")

        let changed = PlannerFixture.refusal(.set(metadata(offset: 3)), at: "Board/Dot", in: document)
        #expect(changed?.message.contains("Pen has no dash offset") == true, "\(String(describing: changed))")
        let changedPath = PlannerFixture.refusal(.set([Self.storagePath: .double(3)]), at: "Board/Dot", in: document)
        #expect(changedPath?.message.contains("Pen has no dash offset") == true, "\(String(describing: changedPath))")
    }
}
