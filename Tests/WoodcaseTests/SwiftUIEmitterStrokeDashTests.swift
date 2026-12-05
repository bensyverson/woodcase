//
//  SwiftUIEmitterStrokeDashTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A dashed stroke in emitted SwiftUI: `StrokeStyle(dash:)` beside the width,
/// cap and join.
struct SwiftUIEmitterStrokeDashTests {
    private static let dashed = #""metadata": {"type": "woodcase", "woodcase": {"strokeDash": [8, 4], "strokeDashOffset": 3}}"#

    /// The page's source with every line's indentation dropped.
    private func page(child: String) throws -> String {
        let json = ##"{"version": "2.19", "children": [{"type": "frame", "id": "root", "name": "Board", "children": [\##(child)]}]}"##
        let document = try PenParser.parse(Data(json.utf8))
        let result = try SwiftUIEmitter.emit(
            document: document, components: [], pages: PageAnalyzer.analyze(document), theme: ThemeAnalyzer.analyze(document)
        )
        let content = try #require(result.files.first { $0.path.hasSuffix("Pages/Board.swift") }).content
        return content.split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.drop { $0 == " " } }
            .joined(separator: "\n")
    }

    @Test("A dashed centered stroke names its dash in its StrokeStyle",
          arguments: [
              #""type": "ellipse", "width": 80, "height": 40"#,
              #""type": "path", "width": 80, "height": 40, "geometry": "M0 0 L80 0 L80 40""#,
          ])
    func centered(keys: String) throws {
        let code = try page(child: """
        {\(keys), "id": "s", "name": "Shape", "stroke": "#FF0000", "strokeWidth": 2, "strokeLinecap": "round", \(Self.dashed)}
        """)
        #expect(code.contains("StrokeStyle(lineWidth: 2, lineCap: .round, dash: [8, 4])"), "\(code)")
        #expect(!code.contains("dashPhase"), "\(code)")
    }

    /// Changed in leaf jCIsgI: a box's dash is fitted to each side, as Pen draws it, so a
    /// centered one of a known size strokes the dashes themselves; it was a dasharray.
    @Test("A dashed centered stroke on a box of known size strokes its dashes fitted to each side",
          arguments: [
              #""type": "rectangle", "width": 80, "height": 40, "cornerRadius": 8"#,
              #""type": "frame", "width": 80, "height": 40, "layout": "none""#,
          ])
    func boxFitted(keys: String) throws {
        let code = try page(child: """
        {\(keys), "id": "s", "name": "Shape", "stroke": "#FF0000", "strokeWidth": 2, "strokeLinecap": "round", \(Self.dashed)}
        """)
        #expect(code.contains("StrokeStyle(lineWidth: 2, lineCap: .round)"), "\(code)")
        #expect(!code.contains("dash: [8, 4]"), "\(code)")
        #expect(code.contains("dashes, fitted to each side"), "a shape of its dashes: \(code)")
    }

    @Test("A dashed inner stroke dashes the band it is drawn as")
    func inner() throws {
        let code = try page(child: """
        {"type": "rectangle", "width": 80, "height": 40, "id": "s", "name": "Shape", "stroke": "#FF0000",
         "strokeWidth": 2, "strokeAlignment": "inner", \(Self.dashed)}
        """)
        #expect(code.contains("dash: [8, 4]"), "\(code)")
        #expect(!code.contains("dashPhase"), "\(code)")
    }

    @Test("A dashed box under a point wide draws its fitted dashes where its outline is, not stretched to the grown box")
    func flatBoxFittedDashesAreOutset() throws {
        let code = try page(child: """
        {"type": "rectangle", "width": 0.5, "height": 60, "id": "s", "name": "Shape", "stroke": "#FF0000",
         "strokeWidth": 2, \(Self.dashed)}
        """)
        #expect(code.contains("dashes, fitted to each side"), "a shape of its dashes: \(code)")
        #expect(code.contains("SDashesShape().penOutset(dx: 2, dy: 0)"), "\(code)")
    }

    @Test("A box whose sides hold more dashes than the most fitted keeps SwiftUI's continuous dash")
    func overCapBoxKeepsContinuousDash() throws {
        // [0.1, 0.1] round 400 × 300: 2000 + 1500 + 2000 + 1500 periods, 7004 dashes.
        let code = try page(child: """
        {"type": "rectangle", "width": 400, "height": 300, "id": "s", "name": "Shape", "stroke": "#FF0000",
         "strokeWidth": 2, "metadata": {"type": "woodcase", "woodcase": {"strokeDash": [0.1, 0.1]}}}
        """)
        #expect(code.contains("dash: [0.1, 0.1]"), "\(code)")
        #expect(!code.contains("fitted to each side"), "\(code)")
        #expect(code.components(separatedBy: "path.addLine").count < 10)
    }

    @Test("A dense dash under the most fitted is fitted, a statement or two per dash")
    func denseDashUnderCapIsFitted() throws {
        // [0.5, 0.5] round 400 × 300: 401 + 301 + 401 + 301 = 1404 dashes, under 4096, so it
        // is drawn exactly, in about 2800 lines of path: the cost the cap bounds.
        let code = try page(child: """
        {"type": "rectangle", "width": 400, "height": 300, "id": "s", "name": "Shape", "stroke": "#FF0000",
         "strokeWidth": 2, "metadata": {"type": "woodcase", "woodcase": {"strokeDash": [0.5, 0.5]}}}
        """)
        #expect(code.contains("fitted to each side"), "\(code)")
        let lines = code.components(separatedBy: "\n").filter { $0.hasPrefix("path.") }.count
        #expect(lines > 1404 && lines <= 2 * 1404 + 8, "\(lines) path lines")
    }
}
