//
//  swiftui-box-dash-probe.swift
//
//  Compiled by `scripts/swiftui-box-dash-probe` beside copies of the SwiftUI support's box-dash
//  templates, and linked against Woodcase, so the generated code's geometry runs next to the
//  library's and the CG renderer's. Modes:
//
//    check                  regression cases that must match the renderer; exits 1 on a miss
//    equivalence            PenBoxDashes.dashes / fits against PenStrokeDash.fittedDashes / fits
//    raster [n]             n random uniform dashed boxes: support region against CG render
//    perside [n]            the same for per-side bands
//    case w h r0 r1 r2 r3 width align cap join dash...   one box (SIDES=t,r,b,l for per side)
//
//  A raster comparison fills the support's path with opaque red and renders the same node with
//  PenRenderer, both at 1x and on a transparent canvas, and counts pixels whose alpha differs by
//  more than half.
//

import CoreGraphics
import Foundation
import SwiftUI
import Woodcase

struct SplitMix: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

var rng = SplitMix(state: 0xDA5)
let arguments = Array(CommandLine.arguments.dropFirst())
let mode = arguments.first ?? "check"
let environment = ProcessInfo.processInfo.environment
let margin = 40.0

/// One stroked rectangle: radii clockwise from the top left, widths top, right, bottom, left.
struct Case: CustomStringConvertible {
    var w, h: Double
    var r: [Double]
    var dash: [Double]
    var width: Double
    var sides: [Double]?
    var align: String
    var cap = "butt"
    var join = "miter"
    /// `rectangle` or `ellipse`; an ellipse is stroked by `PenStrokeRegion`, as the emitter does.
    var shape = "rectangle"

    var description: String {
        "w \(w) h \(h) r \(r) dash \(dash) width \(sides.map { "\($0)" } ?? "\(width)") \(align) cap \(cap) join \(join)"
    }
}

func cornerRadii(_ r: [Double]) -> RectangleCornerRadii {
    RectangleCornerRadii(topLeading: r[0], bottomLeading: r[3], bottomTrailing: r[2], topTrailing: r[1])
}

func json(_ c: Case) -> String {
    let n = { (v: Double) in String(v) }
    let width = c.sides.map { #"{"top": \#(n($0[0])), "right": \#(n($0[1])), "bottom": \#(n($0[2])), "left": \#(n($0[3]))}"# }
        ?? n(c.width)
    return """
    {"version": "2.26", "children": [{"type": "\(c.shape)", "id": "n", "x": \(margin), "y": \(margin), "width": \(n(c.w)),
     "height": \(n(c.h)), "cornerRadius": [\(c.r.map(n).joined(separator: ", "))], "stroke": "#FF0000",
     "strokeWidth": \(width), "strokeAlignment": "\(c.align)", "strokeLinecap": "\(c.cap)", "strokeLinejoin": "\(c.join)",
     "strokeDash": [\(c.dash.map(n).joined(separator: ", "))]}]}
    """
}

/// The region the generated view fills, from the support templates.
func supportPath(_ c: Case) -> Path {
    let rect = CGRect(x: margin, y: margin, width: c.w, height: c.h)
    let alignment: PenStrokeAlignment = c.align == "inner" ? .inside : c.align == "outer" ? .outside : .center
    let dash = c.dash.map { CGFloat($0) }
    if let s = c.sides {
        let widths = EdgeInsets(top: s[0], leading: s[3], bottom: s[2], trailing: s[1])
        return PenSideStroke(widths, alignment: alignment, cornerRadii: cornerRadii(c.r), dash: dash).path(in: rect)
    }
    let cap: CGLineCap = c.cap == "round" ? .round : c.cap == "square" ? .square : .butt
    let join: CGLineJoin = c.join == "round" ? .round : c.join == "bevel" ? .bevel : .miter
    let style = StrokeStyle(lineWidth: c.width, lineCap: cap, lineJoin: join, dash: dash)
    if c.shape == "ellipse" {
        return Ellipse().penStroke(alignment, style: style).path(in: rect)
    }
    return PenDashedBoxStroke(alignment, style: style, dash: dash, cornerRadii: cornerRadii(c.r)).path(in: rect)
}

func alpha(_ image: CGImage) -> [UInt8] {
    let context = CGContext(
        data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    let data = context.data!.assumingMemoryBound(to: UInt8.self)
    return (0 ..< image.width * image.height).map { data[$0 * 4 + 3] }
}

/// Pixels whose alpha differs by more than half, and each side's total coverage in pixels.
func compare(_ c: Case) throws -> (bad: Int, reference: Int, support: Int) {
    let size = CGSize(width: c.w + margin * 2, height: c.h + margin * 2)
    let document = try PenParser.parse(json(c))
    let reference = try alpha(PenRenderer.render(document, layoutRects: PenLayoutEngine.layout(document), size: size)
        .orThrow("the renderer drew nothing"))
    let context = CGContext(
        data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    // The renderer's y-down space.
    context.translateBy(x: 0, y: size.height)
    context.scaleBy(x: 1, y: -1)
    context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
    context.addPath(supportPath(c).cgPath)
    context.fillPath()
    let support = try alpha(context.makeImage().orThrow("no support image"))
    let bad = zip(reference, support).count { abs(Int($0) - Int($1)) > 128 }
    return (bad, reference.reduce(0) { $0 + Int($1) } / 255, support.reduce(0) { $0 + Int($1) } / 255)
}

extension Optional {
    func orThrow(_ message: String) throws -> Wrapped {
        guard let self else { throw NSError(domain: "probe", code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
        return self
    }
}

func randomRadii(_ w: Double, _ h: Double) -> [Double] {
    switch Int.random(in: 0 ..< 4, using: &rng) {
    case 0: return [0, 0, 0, 0]
    case 1: let r = Double.random(in: 0 ... max(w, h), using: &rng); return [r, r, r, r]
    default: return (0 ..< 4).map { _ in Bool.random(using: &rng) ? 0 : Double.random(in: 0 ... max(w, h), using: &rng) }
    }
}

func randomCase(perSide: Bool) -> Case {
    let fraction = { Bool.random(using: &rng) ? 0 : Double.random(in: 0 ..< 1, using: &rng) }
    let w = Double(Int.random(in: 1 ... 240, using: &rng)) + fraction()
    let h = Double(Int.random(in: 1 ... 240, using: &rng)) + fraction()
    var dash = (0 ..< Int.random(in: 1 ... 5, using: &rng)).map { _ in Double(Int.random(in: 0 ... 24, using: &rng)) }
    if !dash.contains(where: { $0 > 0 }) {
        dash[0] = 6
    }
    var sides = (0 ..< 4).map { _ in Double(Int.random(in: 0 ... 12, using: &rng)) }
    if !sides.contains(where: { $0 > 0 }) {
        sides[0] = 4
    }
    return Case(
        w: w, h: h, r: randomRadii(w, h).map { $0.rounded() }, dash: dash, width: Double(Int.random(in: 1 ... 16, using: &rng)),
        sides: perSide ? sides : nil, align: ["inner", "center", "outer"].randomElement(using: &rng)!,
        cap: ["butt", "round", "square"].randomElement(using: &rng)!, join: ["miter", "round", "bevel"].randomElement(using: &rng)!
    )
}

switch mode {
case "check":
    // Each must match the renderer: at most a few antialiasing pixels apart.
    let cases: [(String, Case)] = [
        ("pill, inner", Case(w: 233, h: 100, r: [223, 223, 223, 223], dash: [19, 8], width: 8, align: "inner")),
        ("pill, outer", Case(w: 233, h: 100, r: [223, 223, 223, 223], dash: [19, 8], width: 8, align: "outer")),
        ("corners past half, mixed, inner", Case(w: 233, h: 148, r: [206, 0, 151, 0], dash: [17, 6, 13, 11], width: 15, align: "inner")),
        ("pill, dense dash, inner", Case(w: 233, h: 100, r: [223, 223, 223, 223], dash: [1, 0.2], width: 4, align: "inner")),
        ("zero-length butt dashes, inner", Case(w: 100, h: 60, r: [0, 0, 0, 0], dash: [0, 10], width: 3, align: "inner")),
        ("zero-length butt dashes, outer", Case(w: 100, h: 60, r: [0, 0, 0, 0], dash: [0, 10], width: 3, align: "outer")),
        ("zero-length dashes, per side", Case(w: 200, h: 52, r: [0, 0, 0, 0], dash: [0, 10], width: 0, sides: [3, 9, 3, 9], align: "center")),
        ("dashed per side on a 0 x 0 box is solid", Case(w: 0, h: 0, r: [0, 0, 0, 0], dash: [4, 4], width: 0, sides: [6, 6, 6, 6], align: "center")),
        ("zero-length butt dashes on an ellipse, inner", Case(w: 100, h: 60, r: [0, 0, 0, 0], dash: [0, 10], width: 3, align: "inner", shape: "ellipse")),
        ("zero-length butt dashes on an ellipse, outer", Case(w: 100, h: 60, r: [0, 0, 0, 0], dash: [0, 10], width: 3, align: "outer", shape: "ellipse")),
        ("zero width on an ellipse, inner", Case(w: 100, h: 60, r: [0, 0, 0, 0], dash: [4, 4], width: 0, align: "inner", shape: "ellipse")),
        ("zero width on an ellipse, outer", Case(w: 100, h: 60, r: [0, 0, 0, 0], dash: [4, 4], width: 0, align: "outer", shape: "ellipse")),
        ("zero-length round dashes, per side", Case(w: 200, h: 52, r: [8, 8, 8, 8], dash: [0, 10], width: 0, sides: [3, 9, 3, 9], align: "inner", cap: "round")),
    ]
    var failed = 0
    for (name, c) in cases {
        let result = try compare(c)
        let ok = result.bad <= 8
        if !ok {
            failed += 1
        }
        print("\(ok ? "ok  " : "MISS") \(name): \(result.bad) pixels off; coverage CG \(result.reference), support \(result.support)")
    }
    exit(failed == 0 ? 0 : 1)

case "equivalence":
    var misses = 0
    for _ in 0 ..< 200_000 {
        let lengths = (0 ..< Int.random(in: 1 ... 6, using: &rng)).map { _ -> Double in
            switch Int.random(in: 0 ..< 4, using: &rng) {
            case 0: 0
            case 1: Double.random(in: 0 ... 0.5, using: &rng)
            case 2: pow(10, Double.random(in: -3 ... 3, using: &rng))
            default: Double(Int.random(in: 1 ... 20, using: &rng))
            }
        }
        guard lengths.contains(where: { $0 > 0 }) else { continue }
        let period = (lengths.count.isMultiple(of: 2) ? lengths : lengths + lengths).reduce(0, +)
        let side: Double = switch Int.random(in: 0 ..< 4, using: &rng) {
        case 0: Double.random(in: 0 ... 500, using: &rng)
        case 1: pow(10, Double.random(in: -6 ... 4, using: &rng))
        case 2: period * (Double(Int.random(in: 0 ... 40, using: &rng)) + 0.5)
        default: period * Double(Int.random(in: 1 ... 40, using: &rng))
        }
        let library = PenStrokeDash(lengths: lengths).fittedDashes(along: side)
        let support = PenBoxDashes.dashes(lengths.map { CGFloat($0) }, along: CGFloat(side))
        if library != support.map({ Double($0.lowerBound) ... Double($0.upperBound) }) {
            misses += 1
        }
        let w = Double.random(in: 0 ... 400, using: &rng), h = pow(10, Double.random(in: -3 ... 4, using: &rng))
        let r = randomRadii(w, h)
        let fitsLibrary = Woodcase.PenBoxDashes.fits(
            dash: PenStrokeDash(lengths: lengths), rect: PenRect(x: 3, y: 5, width: w, height: h),
            corners: PenCornerRadius.Corners(topLeft: r[0], topRight: r[1], bottomRight: r[2], bottomLeft: r[3])
        )
        let fitsSupport = PenBoxDashes.fits(lengths.map { CGFloat($0) }, rect: CGRect(x: 3, y: 5, width: w, height: h), cornerRadii: cornerRadii(r))
        if fitsLibrary != fitsSupport {
            misses += 1
        }
    }
    print("equivalence: \(misses) misses")
    exit(misses == 0 ? 0 : 1)

case "raster", "perside":
    let count = arguments.count > 1 ? Int(arguments[1]) ?? 400 : 400
    var results: [(Case, Int)] = []
    for _ in 0 ..< count {
        let c = randomCase(perSide: mode == "perside")
        try results.append((c, compare(c).bad))
    }
    results.sort { $0.1 > $1.1 }
    print("\(results.count { $0.1 > 8 }) of \(count) cases are more than 8 pixels off; worst:")
    for (c, bad) in results.prefix(10) {
        print("  \(bad)  \(c)")
    }

case "case":
    let a = Array(arguments.dropFirst())
    let d = { (i: Int) in Double(a[i])! }
    let sides = environment["SIDES"].map { $0.split(separator: ",").map { Double($0)! } }
    let c = Case(
        w: d(0), h: d(1), r: [d(2), d(3), d(4), d(5)], dash: a[10...].map { Double($0)! }, width: d(6), sides: sides,
        align: a[7], cap: a[8], join: a[9]
    )
    let result = try compare(c)
    print("\(result.bad) pixels off; coverage CG \(result.reference), support \(result.support)")

default:
    print("unknown mode \(mode)")
    exit(2)
}
