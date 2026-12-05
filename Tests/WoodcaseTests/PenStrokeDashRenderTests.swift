import CoreGraphics
import Foundation
import Testing
@testable import Woodcase

/// How the CG renderer dashes a stroke.
///
/// A rectangle's or frame's dash is fitted to each side, as Pen draws format 2.25's
/// `strokeDash` (``PenBoxDashes``). Every other shape's flows continuously around its outline
/// from a pinned start, clockwise on screen, as SVG starts each shape: an ellipse at its
/// rightmost point, a polygon at its first vertex's rounding, a path or line in its own
/// order (integrator's ruling, 2026-10-14). Every probe here strokes 4 pt
/// red, centered, with butt caps, and samples a pixel well inside a dash or a gap.
struct PenStrokeDashRenderTests {
    private typealias Rendering = PenStrokeDashRendering

    /// A node of `type` at 20, 20 stroked 4 pt with `paint`, dashed by `woodcase`.
    private func node(
        _ type: String, width: Int = 100, height: Int = 60, extra: String = "", paint: String = ##""#FF0000""##,
        woodcase: String
    ) -> String {
        """
        {"type": "\(type)", "id": "n", "x": 20, "y": 20, "width": \(width), "height": \(height), "stroke": \(paint),
         "strokeWidth": 4\(extra), "metadata": {"type": "woodcase", "woodcase": {\(woodcase)}}}
        """
    }

    private func inked(_ grid: PixelGrid, _ x: Int, _ y: Int) -> Bool {
        grid.pixel(x, y).a > 200
    }

    private func clear(_ grid: PixelGrid, _ x: Int, _ y: Int) -> Bool {
        grid.pixel(x, y).a < 30
    }

    // MARK: - Rectangles

    // Format 2.25 fits a box's dash to each side, a corner the middle of a dash, as Pen
    // draws it; these replace the continuous flow from `(x + r, y)` that the integrator's
    // ruling of 2026-10-14 chose before Pen drew dashes (leaf jCIsgI).

    @Test("A rectangle's top starts halfway through a dash at its top-left corner")
    func rectangleStartsMidDash() throws {
        // 100 along holds 5 periods: dashes at 0–5, 15–25, …
        let grid = try Rendering.grid(node("rectangle", woodcase: #""strokeDash": [10, 10]"#))
        #expect(inked(grid, 22, 20), "the corner's half dash: \(grid.pixel(22, 20))")
        #expect(clear(grid, 30, 20), "first gap: \(grid.pixel(30, 20))")
        #expect(inked(grid, 40, 20), "second dash: \(grid.pixel(40, 20))")
    }

    @Test("A rounded rectangle's corner is the middle of a dash, its sides running arc middle to arc middle")
    func roundedCornerIsMidDash() throws {
        // The top runs 80 straight plus two half arcs (7.85 each): 95.71 holds 5 periods of
        // 19.14, so its second dash runs 14.36–23.93 along, x 36.5–46.1.
        let grid = try Rendering.grid(node("rectangle", extra: #", "cornerRadius": 10"#, woodcase: #""strokeDash": [10, 10]"#))
        #expect(inked(grid, 23, 23), "the arc's middle: \(grid.pixel(23, 23))")
        #expect(clear(grid, 33, 20), "first gap: \(grid.pixel(33, 20))")
        #expect(inked(grid, 41, 20), "second dash: \(grid.pixel(41, 20))")
    }

    @Test("Each side of a rounded rectangle is fitted on its own")
    func sidesFitSeparately() throws {
        // The right side, 40 straight plus two half arcs, 55.71: 3 periods of 18.57. Its
        // second dash runs y 36.1–45.4, its third y 54.6–63.9.
        let grid = try Rendering.grid(node("rectangle", extra: #", "cornerRadius": 10"#, woodcase: #""strokeDash": [10, 10]"#))
        #expect(inked(grid, 120, 41), "second dash: \(grid.pixel(120, 41))")
        #expect(clear(grid, 120, 50), "gap: \(grid.pixel(120, 50))")
        #expect(inked(grid, 120, 59), "third dash: \(grid.pixel(120, 59))")
    }

    @Test("A painted stroke is dashed too")
    func paintedStrokeIsDashed() throws {
        let gradient = ##"{"type": "gradient", "gradientType": "linear", "colors": [{"color": "#FF0000", "position": 0}, {"color": "#0000FF", "position": 1}]}"##
        let grid = try Rendering.grid(node("rectangle", paint: gradient, woodcase: #""strokeDash": [10, 10]"#))
        #expect(inked(grid, 22, 20), "the corner's half dash: \(grid.pixel(22, 20))")
        #expect(clear(grid, 30, 20), "first gap: \(grid.pixel(30, 20))")
    }

    @Test("A per-side stroke is dashed side by side")
    func perSideIsDashed() throws {
        let grid = try Rendering.grid(node(
            "rectangle", extra: #", "strokeWidth": {"top": 4, "bottom": 4}"#, woodcase: #""strokeDash": [10, 10]"#
        ))
        #expect(inked(grid, 40, 20), "a dash on the top: \(grid.pixel(40, 20))")
        #expect(clear(grid, 30, 20), "a gap on the top: \(grid.pixel(30, 20))")
        #expect(clear(grid, 20, 50), "no left side: \(grid.pixel(20, 50))")
    }

    // MARK: - Ellipses, paths, polygons

    @Test("An ellipse's dashes start at its rightmost point and run clockwise, down the right side")
    func ellipseStartsRightRunsClockwise() throws {
        // A 6-long dash then a 34-long gap: just below the start is inked; just above it is
        // the end of the outline, which falls in a gap — reversed, the two would swap.
        let grid = try Rendering.grid(node("ellipse", woodcase: #""strokeDash": [6, 34]"#))
        #expect(inked(grid, 119, 52), "just below the start: \(grid.pixel(119, 52))")
        #expect(clear(grid, 119, 47), "just above the start: \(grid.pixel(119, 47))")
    }

    @Test("A path's dashes start at its first point and flow on around its corners")
    func pathInItsOwnOrder() throws {
        let grid = try Rendering.grid(node(
            "path", extra: #", "geometry": "M0 0 L100 0 L100 60""#, woodcase: #""strokeDash": [10, 10]"#
        ))
        #expect(inked(grid, 25, 20), "first dash: \(grid.pixel(25, 20))")
        #expect(clear(grid, 35, 20), "first gap: \(grid.pixel(35, 20))")
        #expect(inked(grid, 120, 25), "105 along, past the corner: \(grid.pixel(120, 25))")
        #expect(clear(grid, 120, 35), "115 along: \(grid.pixel(120, 35))")
    }

    // MARK: - Outlines, pinned

    @Test("A rounded rectangle's outline starts at (x + r, y) and runs right")
    func roundedRectangleOutlineStart() throws {
        let node = PenNode(id: "r", common: PenNodeCommon(), kind: .rectangle(PenNode.RectangleData(
            cornerRadius: .uniform(.literal(10))
        )))
        let path = try #require(PenShapeBuilder.buildPath(for: node, rect: PenRect(x: 0, y: 0, width: 100, height: 60)))
        let points = Self.points(of: path)
        #expect(points.first == CGPoint(x: 10, y: 0))
        #expect(points.dropFirst().first == CGPoint(x: 90, y: 0), "then right along the top: \(points)")
    }

    @Test("A rounded polygon's outline starts where its first vertex's rounding ends, not short of it")
    func roundedPolygonOutlineStart() throws {
        let rect = PenRect(x: 0, y: 0, width: 100, height: 100)
        let radius = 10.0
        let outline = try #require(PenShapeGeometry.polygon(in: rect, sides: 3, cornerRadius: radius))
        guard case let .command(.move(to: start))? = outline.elements.first else {
            Issue.record("the outline does not open with a move: \(outline.elements)")
            return
        }
        let vertices = try #require(PenShapeGeometry.polygonVertices(in: rect, sides: 3))
        let (v0, v1, last) = (vertices[0], vertices[1], vertices[2])
        let toNext = (x: v1.x - v0.x, y: v1.y - v0.y)
        let toLast = (x: last.x - v0.x, y: last.y - v0.y)
        let lengthNext = (toNext.x * toNext.x + toNext.y * toNext.y).squareRoot()
        let lengthLast = (toLast.x * toLast.x + toLast.y * toLast.y).squareRoot()
        let angle = acos((toNext.x * toLast.x + toNext.y * toLast.y) / (lengthNext * lengthLast))
        let along = radius / tan(angle / 2)
        #expect(abs(start.x - (v0.x + toNext.x / lengthNext * along)) < 1e-9, "\(start)")
        #expect(abs(start.y - (v0.y + toNext.y / lengthNext * along)) < 1e-9, "\(start)")
    }

    /// Every point a path's elements end on, in order.
    private static func points(of path: CGPath) -> [CGPoint] {
        var points: [CGPoint] = []
        path.applyWithBlock { element in
            let element = element.pointee
            switch element.type {
            case .moveToPoint, .addLineToPoint: points.append(element.points[0])
            case .addQuadCurveToPoint: points.append(element.points[1])
            case .addCurveToPoint: points.append(element.points[2])
            case .closeSubpath: break
            @unknown default: break
            }
        }
        return points
    }
}
