//
//  DocumentLinterConnectionEndTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// `connection-end-missing`: a connection whose source or target names no node, so it
/// joins nothing and Woodcase draws nothing for it.
@MainActor
struct DocumentLinterConnectionEndTests {
    private func findings(source: String = "A", target: String) throws -> [LintFinding] {
        let json = """
        {"version": "2.20", "children": [
          {"type": "rectangle", "id": "A", "x": 0, "y": 0, "width": 40, "height": 20},
          {"type": "rectangle", "id": "B", "x": 100, "y": 0, "width": 40, "height": 20},
          {"type": "frame", "id": "Card", "reusable": true, "x": 0, "y": 100, "width": 80, "height": 40,
           "layout": "none", "children": [
            {"type": "rectangle", "id": "Label", "x": 0, "y": 0, "width": 20, "height": 20}]},
          {"type": "ref", "id": "Inst", "ref": "Card", "x": 200, "y": 100},
          {"type": "connection", "id": "C", "name": "Link", "source": {"path": "\(source)", "anchor": "right"},
           "target": {"path": "\(target)", "anchor": "left"}, "stroke": "#000000"}
        ]}
        """
        let document = try EditableDocument(from: PenParser.parse(json))
        return try DocumentLinter.findings(in: document).filter { $0.check == .connectionEndMissing }
    }

    @Test("A target naming no node is a warning naming the end and its path")
    func danglingTarget() throws {
        let found = try findings(target: "Gone")
        let finding = try #require(found.first)
        #expect(found.count == 1)
        #expect(finding.nodeID == "C")
        #expect(finding.severity == .warning)
        #expect(finding.message.contains("target"), "\(finding.message)")
        #expect(finding.message.contains("\"Gone\""), "\(finding.message)")
        #expect(!finding.message.contains("source"), "\(finding.message)")
    }

    @Test("Both ends naming no node is one finding naming both")
    func bothDangling() throws {
        let found = try findings(source: "Lost", target: "Gone")
        #expect(found.count == 1)
        let message = try #require(found.first).message
        #expect(message.contains("\"Lost\"") && message.contains("\"Gone\""), "\(message)")
    }

    @Test("An end naming a node, an instance or a node inside one is not named", arguments: ["B", "Inst", "Inst/Label"])
    func found(_ target: String) throws {
        let found = try findings(source: "Lost", target: target)
        #expect(found.count == 1)
        let message = try #require(found.first).message
        #expect(message.contains("source \"Lost\"") && !message.contains("target"), "\(message)")
    }
}
