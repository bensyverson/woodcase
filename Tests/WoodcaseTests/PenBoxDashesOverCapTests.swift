#if os(macOS)

    import Foundation
    import Testing
    @testable import Woodcase

    /// A box whose sides would hold more than ``PenStrokeDash/maximumFittedDashes`` is not
    /// fitted: every target dashes a uniform stroke continuously, as any other shape, and
    /// draws a per-side band solid, so a file's dash of tiny lengths stays bounded.
    struct PenBoxDashesOverCapTests {
        /// A 400 × 300 rectangle at 20, 20 stroked 2 pt red, with `stroke` and `dash`.
        private func node(_ dash: String, stroke: String = #""strokeWidth": 2"#) -> String {
            """
            {"type": "rectangle", "id": "n", "name": "Box", "x": 20, "y": 20, "width": 400, "height": 300,
             "stroke": "#FF0000", \(stroke), "strokeDash": \(dash)}
            """
        }

        private func svg(_ node: String) throws -> String {
            let fixture = try SVGExportFixture("[\(node)]")
            let data = try #require(SVGExporter.data(
                fixture.document, layoutRects: fixture.rects, rootNodeIDs: ["n"], bounds: nil, imageProvider: { _ in nil }
            ))
            return try #require(String(data: data, encoding: .utf8))
        }

        @Test("The renderer draws a dash of tiny lengths on a box without trapping or hanging")
        func rendererDrawsTinyLengths() throws {
            let grid = try PenStrokeDashRendering.grid(node("[1e-300, 1e-300]"))
            #expect(grid.pixel(100, 20).a > 0, "the stroke draws: \(grid.pixel(100, 20))")
        }

        @Test("The SVG export writes an over-cap box's dash as a dasharray on its outline")
        func svgWritesDasharray() throws {
            let text = try svg(node("[0.1, 0.1]"))
            #expect(text.contains(#"stroke-dasharray="0.1 0.1""#), "\(text)")
            #expect(text.count < 20000, "\(text.count) characters")
        }

        @Test("The SVG export fills an over-cap per-side band solid")
        func svgPerSideIsSolid() throws {
            let text = try svg(node("[1e-300, 1e-300]", stroke: #""strokeWidth": {"top": 4, "left": 2}"#))
            #expect(text.contains("evenodd"), "\(text)")
            #expect(text.count < 20000, "\(text.count) characters")
        }

        @Test("React strokes an over-cap box's outline with a dasharray")
        func reactWritesDasharray() throws {
            let page = #"{"version": "2.26", "children": [{"type": "frame", "id": "Card1", "name": "Card", "reusable": true, "layout": "vertical", "children": [\#(node("[0.1, 0.1]"))]}]}"#
            let document = try PenParser.parse(Data(page.utf8))
            let files = ReactEmitter.emit(
                document: document, components: ComponentAnalyzer.analyze(document), theme: ThemeAnalyzer.analyze(document)
            ).files
            let content = try #require(files.first { $0.path == "components/Card.tsx" }).content
            #expect(content.contains(#"strokeDasharray="0.1 0.1""#), "\(content)")
            #expect(content.count < 20000, "\(content.count) characters")
        }
    }

#endif
