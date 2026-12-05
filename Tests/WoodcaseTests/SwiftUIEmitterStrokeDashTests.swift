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

    /// A box's dashes are fitted to each side at run time, by the support's `PenDashedBoxStroke`
    /// (leaf zIv1Jh), so one call draws them whatever the box's size and alignment; before it, a
    /// centered stroke of a box of known size baked them into a declared shape.
    @Test("A dashed centered stroke on a box names its dash to PenDashedBoxStroke, which fits it to each side",
          arguments: [
              #""type": "rectangle", "width": 80, "height": 40, "cornerRadius": 8"#,
              #""type": "frame", "width": 80, "height": 40, "layout": "none""#,
          ])
    func boxFitted(keys: String) throws {
        let code = try page(child: """
        {\(keys), "id": "s", "name": "Shape", "stroke": "#FF0000", "strokeWidth": 2, "strokeLinecap": "round", \(Self.dashed)}
        """)
        #expect(
            code.contains("PenDashedBoxStroke(.center, style: StrokeStyle(lineWidth: 2, lineCap: .round), dash: [8, 4]"), "\(code)"
        )
        #expect(!code.contains("fitted to each side"), "no baked shape: \(code)")
        #expect(!code.contains("path.addLine"), "\(code)")
    }

    @Test("A box's dash carries the corner radii the box rounds")
    func boxDashCarriesCorners() throws {
        let code = try page(child: """
        {"type": "rectangle", "width": 80, "height": 40, "cornerRadius": 8, "id": "s", "name": "Shape", "stroke": "#FF0000",
         "strokeWidth": 2, \(Self.dashed)}
        """)
        #expect(
            code.contains("cornerRadii: RectangleCornerRadii(topLeading: 8, bottomLeading: 8, bottomTrailing: 8, topTrailing: 8)"),
            "\(code)"
        )
    }

    @Test("A dashed box whose size is only known at layout time is dashed at run time too")
    func unknownSizeBox() throws {
        let code = try page(child: """
        {"type": "rectangle", "width": "fill_container", "height": 40, "id": "s", "name": "Shape", "stroke": "#FF0000",
         "strokeWidth": 2, \(Self.dashed)}
        """)
        #expect(code.contains("PenDashedBoxStroke(.center, lineWidth: 2, dash: [8, 4]"), "\(code)")
        #expect(!code.contains("StrokeStyle(lineWidth: 2, dash:"), "not SwiftUI's continuous dash: \(code)")
    }

    @Test("A dashed inner or outer stroke on a box is PenDashedBoxStroke, which clips the dashes to the outline",
          arguments: [("inner", "inside"), ("outer", "outside")])
    func alignedBox(alignment: String, name: String) throws {
        let code = try page(child: """
        {"type": "rectangle", "width": 80, "height": 40, "id": "s", "name": "Shape", "stroke": "#FF0000",
         "strokeWidth": 2, "strokeAlignment": "\(alignment)", \(Self.dashed)}
        """)
        #expect(code.contains("PenDashedBoxStroke(.\(name), lineWidth: 2, dash: [8, 4]"), "\(code)")
        #expect(!code.contains("dashPhase"), "\(code)")
    }

    @Test("A dashed inner stroke on a shape that is not a box keeps SwiftUI's dash in the band it is drawn as")
    func innerEllipse() throws {
        let code = try page(child: """
        {"type": "ellipse", "width": 80, "height": 40, "id": "s", "name": "Shape", "stroke": "#FF0000",
         "strokeWidth": 2, "strokeAlignment": "inner", \(Self.dashed)}
        """)
        #expect(code.contains("dash: [8, 4]"), "\(code)")
        #expect(!code.contains("PenDashedBoxStroke"), "\(code)")
    }

    @Test("A dashed box under a point wide draws its fitted dashes where its outline is, not stretched to the grown box")
    func flatBoxFittedDashesAreOutset() throws {
        let code = try page(child: """
        {"type": "rectangle", "width": 0.5, "height": 60, "id": "s", "name": "Shape", "stroke": "#FF0000",
         "strokeWidth": 2, \(Self.dashed)}
        """)
        #expect(code.contains("PenDashedBoxStroke(.center, lineWidth: 2, dash: [8, 4]"), "\(code)")
        #expect(code.contains(".penOutset(dx: 2, dy: 0)"), "\(code)")
    }

    @Test("A dense dash is one call, however many dashes the box holds")
    func denseDashIsOneCall() throws {
        // [0.1, 0.1] round 400 × 300 is 7004 dashes, past the most a box is fitted with, so the
        // support draws it continuously; [0.5, 0.5] is 1404, fitted. Either is one line of code.
        for lengths in ["0.1, 0.1", "0.5, 0.5"] {
            let code = try page(child: """
            {"type": "rectangle", "width": 400, "height": 300, "id": "s", "name": "Shape", "stroke": "#FF0000",
             "strokeWidth": 2, "metadata": {"type": "woodcase", "woodcase": {"strokeDash": [\(lengths)]}}}
            """)
            #expect(code.contains("PenDashedBoxStroke(.center, lineWidth: 2, dash: [\(lengths)]"), "\(code)")
            #expect(code.components(separatedBy: "\n").count < 80, "\(code)")
        }
    }

    @Test("A dashed per-side stroke on a box names the dash to PenSideStroke, which cuts the band into it",
          arguments: [("inner", "inside"), ("center", "center"), ("outer", "outside")])
    func perSide(alignment: String, name: String) throws {
        let code = try page(child: """
        {"type": "rectangle", "width": 80, "height": 40, "cornerRadius": 6, "id": "s", "name": "Shape", "stroke": "#FF0000",
         "strokeWidth": {"top": 2, "right": 4, "bottom": 6, "left": 8}, "strokeAlignment": "\(alignment)", \(Self.dashed)}
        """)
        #expect(code.contains("alignment: .\(name)"), "\(code)")
        #expect(code.contains("), dash: [8, 4])"), "\(code)")
    }

    @Test("A solid per-side stroke names no dash")
    func solidPerSide() throws {
        let code = try page(child: """
        {"type": "rectangle", "width": 80, "height": 40, "id": "s", "name": "Shape", "stroke": "#FF0000",
         "strokeWidth": {"top": 2, "right": 4, "bottom": 6, "left": 8}}
        """)
        #expect(code.contains("PenSideStroke("), "\(code)")
        #expect(!code.contains("dash:"), "\(code)")
    }

    /// The support is emitted source, not compiled by the library, so its copy of the cap is
    /// pinned to the library's: past it a box dashes continuously on every target.
    @Test("The support's cap on a box's fitted dashes is the library's")
    func supportCapMatchesLibrary() throws {
        let support = try #require(SwiftUIEmitter.supportTemplates()["PenSupport+BoxDashes.swift"])
        #expect(support.contains("maximumFittedDashes = \(PenStrokeDash.maximumFittedDashes)"))
    }
}
