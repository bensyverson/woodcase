//
//  ConnectorLintRetirementTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
import Woodcase

/// `pen-deletes-connection` is retired: Woodcase writes every connection as a path Pen
/// keeps, so a connection in the model is no longer one a Pen save deletes.
struct ConnectorLintRetirementTests {
    @Test("No lint check is named pen-deletes-connection")
    func retired() {
        #expect(LintCheck(rawValue: "pen-deletes-connection") == nil)
    }

    @Test("A document with a connection lints clean of any connector warning")
    func connectionLintsClean() throws {
        let json = #"""
        {"version":"\#(PenDocument.currentFormatVersion)","children":[
         {"id":"A","type":"rectangle","x":0,"y":0,"width":40,"height":40},
         {"id":"B","type":"rectangle","x":200,"y":0,"width":40,"height":40},
         {"id":"C","type":"connection","source":{"path":"A","anchor":"right"},"target":{"path":"B","anchor":"left"},
          "stroke":"#000000"}]}
        """#
        let document = try EditableDocument(from: PenParser.parse(Data(json.utf8)))
        #expect(try DocumentLinter.findings(in: document).filter { $0.nodeID == "C" }.isEmpty)
    }
}
