//
//  DocumentLinterPenDeletesConnectionTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
import Woodcase

/// `pen-deletes-connection`: Pen deletes a `connection` node when it saves the file.
struct DocumentLinterPenDeletesConnectionTests {
    private static func findings(_ children: String) throws -> [LintFinding] {
        let json = #"{"version":"\#(PenDocument.currentFormatVersion)","children":[\#(children)]}"#
        let document = try EditableDocument(from: PenParser.parse(Data(json.utf8)))
        return try DocumentLinter.findings(in: document).filter { $0.check == .penDeletesConnection }
    }

    private static let boxes = """
    {"id":"A","type":"rectangle","name":"Start","x":0,"y":0,"width":40,"height":40},
    {"id":"B","type":"rectangle","name":"End","x":200,"y":0,"width":40,"height":40}
    """

    private static func connection(_ id: String, name: String) -> String {
        """
        {"id":"\(id)","type":"connection","name":"\(name)",
         "source":{"path":"A","anchor":"right"},"target":{"path":"B","anchor":"left"}}
        """
    }

    @Test("A connection is named, with a warning that Pen's save deletes it")
    func namesTheConnection() throws {
        let findings = try Self.findings("\(Self.boxes),\(Self.connection("C1", name: "Step"))")

        let finding = try #require(findings.first)
        #expect(findings.count == 1)
        #expect(finding.nodeID == "C1")
        #expect(finding.path == "Step")
        #expect(finding.severity == .warning)
        #expect(finding.message.contains("Pen"))
        #expect(finding.message.contains("delete"))
    }

    @Test("Each connection gets its own finding, in document order")
    func oneFindingEach() throws {
        let findings = try Self.findings(
            "\(Self.boxes),\(Self.connection("C1", name: "Step")),\(Self.connection("C2", name: "Back"))"
        )
        #expect(findings.map(\.nodeID) == ["C1", "C2"])
    }

    @Test("A document without connections has no finding")
    func noConnections() throws {
        #expect(try Self.findings(Self.boxes).isEmpty)
    }
}
