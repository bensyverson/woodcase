#if os(macOS)

    import Foundation
    import Testing
    @testable import Woodcase

    /// A sweep of degenerate dashed boxes through every backend: none traps, and no output
    /// carries a NaN or an infinity.
    struct PenStrokeDashDegenerateSweepTests {
        private static let dashes = [
            "[1000000, 1]", "[0, 8]", "[3]", "[5, 0]", "[1, 2, 3]", "[0.001, 1000]", "[0, 0, 4]", "[1e-300, 1e-300]",
        ]
        private static let boxes = [
            #""width": 0, "height": 60"#, #""width": 60, "height": 0"#, #""width": 0, "height": 0"#,
            #""width": 1, "height": 1"#, #""width": 100, "height": 60"#,
            #""width": 100, "height": 60, "cornerRadius": 1000"#,
            #""width": 100, "height": 60, "cornerRadius": [0, 1000, 7, 50]"#,
            #""width": 0.5, "height": 60, "cornerRadius": 4"#,
        ]
        private static let strokes = [
            #""strokeWidth": 4"#, #""strokeWidth": 4, "strokeAlignment": "inner""#,
            #""strokeWidth": 4, "strokeAlignment": "outer""#,
            #""strokeWidth": {"top": 4, "right": 0, "bottom": 2}"#,
            #""strokeWidth": {"top": 0, "left": 6}, "strokeAlignment": "outer""#,
        ]

        private func bad(_ text: String) -> Bool {
            text.lowercased().contains(/(^|[^a-z])(nan|inf|infinity)([^a-z]|$)/)
        }

        @Test("Degenerate dashed boxes draw and emit finite geometry on every target")
        func sweep() throws {
            var problems: [String] = []
            for type in ["rectangle", "frame"] {
                for box in Self.boxes {
                    for stroke in Self.strokes {
                        for dash in Self.dashes {
                            let node = """
                            {"type": "\(type)", "id": "n", "name": "N", "x": 20, "y": 20, \(box), "layout": "none",
                             "stroke": "#FF000080", \(stroke), "strokeDash": \(dash)}
                            """
                            let label = "\(type) \(box) \(stroke) \(dash)"
                            _ = try PenStrokeDashRendering.grid(node)
                            let fixture = try SVGExportFixture("[\(node)]")
                            if let data = SVGExporter.data(
                                fixture.document, layoutRects: fixture.rects, rootNodeIDs: ["n"], bounds: nil, imageProvider: { _ in nil }
                            ), let text = String(data: data, encoding: .utf8), bad(text) {
                                problems.append("SVG: \(label)")
                            }
                            let page = #"{"version": "2.26", "children": [{"type": "frame", "id": "root", "name": "Board", "layout": "none", "width": 200, "height": 200, "children": [\#(node)]}]}"#
                            let document = try PenParser.parse(Data(page.utf8))
                            let swiftUI = try SwiftUIEmitter.emit(
                                document: document, components: [], pages: PageAnalyzer.analyze(document),
                                theme: ThemeAnalyzer.analyze(document)
                            )
                            // The support templates name `.infinity` in their own code: read the page alone.
                            if swiftUI.files.contains(where: { $0.path.hasSuffix("Pages/Board.swift") && bad($0.content) }) {
                                problems.append("SwiftUI: \(label)")
                            }
                            let react = ReactEmitter.emit(
                                document: document, components: ComponentAnalyzer.analyze(document), theme: ThemeAnalyzer.analyze(document)
                            )
                            if react.files.contains(where: { bad($0.content) }) {
                                problems.append("React: \(label)")
                            }
                        }
                    }
                }
            }
            #expect(problems.isEmpty, "\(problems.joined(separator: "\n"))")
        }
    }
#endif
