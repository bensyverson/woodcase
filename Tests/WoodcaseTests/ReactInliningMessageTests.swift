//
//  ReactInliningMessageTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// The warning for an inlined instance names the override keys the decision found no call to
/// carry, and not the slot fill the call would have passed.
struct ReactInliningMessageTests {
    @Test("A slot fill beside an unmapped key is not named by the warning")
    func slotFillIsNotUnmapped() throws {
        let url = SwiftUIFixtures.directory.appendingPathComponent("slots-screen.pen")
        var root = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        var nodes = try #require(root["children"] as? [[String: Any]])
        let boardIndex = try #require(nodes.firstIndex { $0["id"] as? String == "board" })
        var board = nodes[boardIndex]
        var refs = try #require(board["children"] as? [[String: Any]])
        let filled = try #require(refs.firstIndex { $0["id"] as? String == "screenFilled" })
        var descendants = try #require(refs[filled]["descendants"] as? [String: Any])
        descendants["screenTitle"] = ["fill": "#123456"]
        refs[filled]["descendants"] = descendants
        board["children"] = refs
        nodes[boardIndex] = board
        root["children"] = nodes
        let document = try PenParser.parse(JSONSerialization.data(withJSONObject: root))
        let diagnostics = PenDiagnosticCollector()
        _ = ReactEmitter.emit(
            document: document, components: ComponentAnalyzer.analyze(document),
            pages: PageAnalyzer.analyze(document), theme: ThemeAnalyzer.analyze(document),
            diagnostics: diagnostics
        )
        let warning = try #require(diagnostics.diagnostics.first { $0.nodeID == "screenFilled" })
        #expect(warning.message.contains("screenTitle"), "\(warning.message)")
        #expect(!warning.message.contains("list"), "\(warning.message)")
    }
}
