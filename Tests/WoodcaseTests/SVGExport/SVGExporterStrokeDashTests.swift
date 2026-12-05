#if os(macOS)

    import Foundation
    import Testing
    @testable import Woodcase

    /// A dashed stroke in an SVG export: `stroke-dasharray`, never a `stroke-dashoffset`, on the
    /// stroked outline, which starts where the CG renderer's does, so the dashes land alike;
    /// a box's dashes, fitted to each side, drawn as they are (``PenBoxDashes``).
    struct SVGExporterStrokeDashTests {
        private typealias Fixture = SVGExportFixture

        private func svg(_ keys: String, paint: String = ##""#FF0000""##) throws -> XMLDocument {
            let fixture = try Fixture("""
            [{"id": "n", \(keys), "stroke": \(paint), "strokeWidth": 2,
              "metadata": {"type": "woodcase", "woodcase": {"strokeDash": [8, 4], "strokeDashOffset": 3}}}]
            """)
            return try #require(try fixture.svg(["n"]))
        }

        @Test("A dashed stroke writes its dash and no offset",
              arguments: [
                  #""type": "ellipse", "width": 80, "height": 40"#,
                  #""type": "path", "width": 80, "height": 40, "geometry": "M0 0 L80 0 L80 40""#,
                  #""type": "line", "width": 80, "height": 0"#,
              ])
        func dashed(keys: String) throws {
            let xml = try svg(keys)
            let stroked = try Fixture.elements("path", in: xml).filter { Fixture.attribute("stroke", of: $0) != nil }
            let path = try #require(stroked.first)
            #expect(Fixture.attribute("stroke-dasharray", of: path) == "8 4")
            // The fixture holds a retired strokeDashOffset: Pen has no offset, so none is written.
            #expect(Fixture.attribute("stroke-dashoffset", of: path) == nil)
        }

        /// Changed in leaf jCIsgI: a box's dash is fitted to each side, as Pen draws it, so
        /// its stroke draws the dashes themselves; it was the outline with a dasharray.
        @Test("A box's dash is fitted to each side: the stroke draws the dashes, with no dasharray",
              arguments: [
                  #""type": "rectangle", "width": 80, "height": 40, "cornerRadius": 8"#,
                  #""type": "frame", "width": 80, "height": 40"#,
              ])
        func boxFitted(keys: String) throws {
            let xml = try svg(keys)
            let stroked = try Fixture.elements("path", in: xml).filter { Fixture.attribute("stroke", of: $0) != nil }
            let path = try #require(stroked.first)
            #expect(Fixture.attribute("stroke-dasharray", of: path) == nil)
            let d = try #require(Fixture.attribute("d", of: path))
            // Each side holds whole periods of 12, a dash at each corner: more than one subpath.
            #expect(d.filter { $0 == "M" }.count > 4, "\(d)")
        }

        @Test("A per-side stroke's band is cut into its dashes")
        func perSideDashed() throws {
            let fixture = try Fixture("""
            [{"id": "n", "type": "rectangle", "width": 80, "height": 40, "stroke": "#FF0000",
              "strokeWidth": {"top": 2, "bottom": 2}, "strokeDash": [8, 4]}]
            """)
            let xml = try #require(try fixture.svg(["n"]))
            let filled = try Fixture.elements("path", in: xml).filter { Fixture.attribute("fill", of: $0) != "none" }
            let d = try #require(filled.last.flatMap { Fixture.attribute("d", of: $0) })
            // Dashes along the top and along the bottom, each its own piece of the band.
            #expect(d.filter { $0 == "M" }.count > 4, "\(d)")
        }
    }

#endif
