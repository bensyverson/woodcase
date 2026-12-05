# Rendering .pen Documents

An overview of how the renderer turns a laid-out document into pixels.

## Overview

``PenRenderer`` is the final stage of the Woodcase pipeline. It takes a ``PenDocument`` and a dictionary of layout rectangles (from ``PenLayoutEngine``) and produces a `CGImage`.

```swift
let penFileDir = penFileURL.deletingLastPathComponent()
let image = PenRenderer.render(
    document,
    layoutRects: rects,
    size: CGSize(width: 800, height: 600),
    scale: 2,
    imageProvider: PenRenderer.imageProvider(relativeTo: penFileDir)
)
```

The renderer walks the document tree depth-first, drawing each node at its computed position. It supports shapes, fills, gradients, text, strokes, transforms, effects, and compositing.

## Architecture

The renderer is composed of several internal helper types, each responsible for a specific concern:

| Helper | Responsibility |
|--------|---------------|
| `PenShapeBuilder` | Draws the outline `PenShapeGeometry` computes for each node (rectangles, ellipses, polygons, lines, SVG paths) as a `CGPath` — see *Shape Geometry* |
| `PenFillRenderer` | Renders solid, gradient and image fills through a clip (a path and its fill rule) over a paint domain (the node's box) |
| `PenStrokeRenderer` | Renders a ``PenStrokable`` node's stroke — paint, width, alignment, linecap and linejoin |
| `PenTextRenderer` | Renders text via Core Text — a lone solid color directly, any other paint through the glyph outlines |
| `PenIconFontRenderer` | Renders icon font glyphs via Core Text single-glyph drawing, painted as text is |
| `PenTransformBuilder` | Builds `CGAffineTransform` from rotation and flip properties |
| `PenEffectRenderer` | Renders outer shadows, inner shadows, layer blur and background blur |
| `PenShadowSilhouette` | The opaque shape an outer shadow is cast by |
| `PenGaussianBlur` | The CPU Gaussian both blurs use, on encoded sRGB values |

These helpers are `internal` — only ``PenRenderer``, ``PenColorParser``, ``PenHexColor``, ``PenSVGPathParser`` (with ``PenPath``, ``PenPathCommand``, ``PenPoint`` and the path-editing types of <doc:EditingPaths>), ``PenBrowserPlaceholder/Style``, and the ``PenBlendMode`` extension are public API.

``PenHexColor`` is the format's one hex color grammar (`#RGB`, `#RRGGBB`, `#RRGGBBAA`, the `#` optional; `#RGBA` and signed numbers refused). It needs only Foundation, and ``PenColorParser`` wraps its result into a `CGColor`. The mesh core does not use it: Pen's mesh reads its color strings its own way (``PenMeshColor/init(penMesh:)``, <doc:PenMeshGradients>).

## Shape Geometry

A node's outline is decided once, without CoreGraphics, and drawn by a thin CoreGraphics
layer. `Sources/Woodcase/Geometry/` is pure Swift and Foundation, so the code emitters
read the same outline the renderer draws.

- ``PenPath`` is the parse of a `path` node's SVG `geometry`: a list of
  ``PenPathCommand``s — move, line, quadratic, cubic, close — fully resolved. Relative
  commands are absolute, `H`/`V` are lines, the reflected control point of `S`/`T` is
  written out, and every elliptical arc is converted to cubics (at most 90° each, per
  the SVG implementation notes; the last ends exactly on the arc's end point).
  ``PenPath/mapped(onto:viewBox:)`` maps it onto the node's box, through its viewBox or by
  stretching its ``PenPath/tightBounds``. ``PenPath/svgPathData`` writes it back as SVG path
  data that parses back equal, and ``PenPath/contours`` reads it as the anchors an editor
  edits — see <doc:EditingPaths>.
- `PenShapeGeometry` computes every shape's `PenShapeOutline`: rectangles (plain, uniformly
  rounded, or per-corner with tangent arcs), ellipses, rings, pie slices and arc donuts,
  polygons (sharp or rounded), lines and mapped paths, and the fill rule each is filled with.
  Beyond the path commands an outline uses only primitives that CoreGraphics and SwiftUI's
  `Path` both provide under the same name — `addArc(tangent1End:tangent2End:radius:)`,
  a unit-circle `addArc(center:radius:startAngle:endAngle:clockwise:transform:)` scaled onto
  the ellipse, `addRect`, `addRoundedRect` and `addEllipse` — so each element maps
  one-to-one onto either. One exception: a uniformly rounded rectangle is drawn into a
  `CGPath` as four tangent arcs from `(x + r, y)`, not with `addRoundedRect`, which starts
  at the right edge's middle — every outline starts where SVG starts the shape, so a
  dashed stroke's pattern does too (*Dashed strokes*, below). A rounded polygon starts
  exactly where its first vertex's rounding ends. `PenShapeOutline.svgPathData(number:)` writes the same outline as
  SVG path data, through the writer ``PenPath/svgPathData`` uses, — an elliptical arc as an SVG `A` between its end points, a tangent arc as
  its lead-in line and circular arc — which is how the React emitter draws an arc or a ring.
- `PenShapeBuilder` and ``PenSVGPathParser`` are the CoreGraphics side: they build a
  `CGPath` from the outline, element for element, and nothing more.

The parser is lenient where Pen is: whitespace and commas separate, a sign or a second
decimal point starts a new number, an unknown non-letter character is skipped, and an
arc flag may be written without a separator (`a5 5 0 0110 0`). It rejects data that
starts with a number, names a command SVG does not define, or runs out of arguments.

## Render Order

For each node, the renderer follows this sequence:

1. **Skip** if the node is disabled or non-visual
2. **Translate** the context to the node's position
3. **Transform** — apply rotation and flip around the center of the node's unturned box, centered in its layout rect (a `group`'s box is its children's union, and the context then moves to the group's anchor — see *Transforms*)
4. **Background blur** — capture the backdrop under the node and blur it
5. **Group** — below opacity 1 or at a blend mode, open the node's isolated group layer (*Compositing*); the blurred backdrop is drawn into it, clipped to the node's shape
6. **Own content, in Pen's paint order** — outer shadows, then fills (or text, icon glyphs), then inner shadows, then the stroke; a layer blur wraps this and the children when present
7. **Children** — inside the frame's clip, when it clips; a frame's clip never cuts its own shadow or stroke
8. **Restore** — close the group layer, blending it onto what lies beneath, and restore graphics state

## Coordinate System

The .pen format uses a top-left origin (y increases downward), while CoreGraphics uses a bottom-left origin (y increases upward). The renderer flips the coordinate system once at context creation:

```
context.translateBy(x: 0, y: size.height)
context.scaleBy(x: 1, y: -1)
```

All subsequent drawing uses top-left coordinates. Core Text requires a local re-flip since it draws in native CG coordinates.

### Which rect frames a render

A node has three extents (<doc:PenEngine>, *Three extents*), and a renderer reads two of
them. It draws each node through its placement (``PenPlacement``: the box and the map
into its parent, which `PenRenderer.enter` applies to the context), never through its
layout rect directly. And it frames a render on one of two rects: the layout rect
(``PenRect``), which the sizing entry point
``PenRenderer/render(_:layoutRects:size:scale:colorSpace:rootNodeID:pageID:overrides:imageProvider:postIt:)``
draws a subtree at, so an outer stroke, a shadow or an overhanging child is cut off at
its edge; or the painted extent (``PenLayoutEngine/paintedExtent(of:rect:layoutRects:)``),
which is what Pen frames an export on. To render the painted extent, position a context
at that rect's origin and size and draw through the context entry point,
``PenRenderer/render(_:layoutRects:into:rootNodeID:pageID:overrides:imageProvider:postIt:)``, as
`woodcase shot --extent painted` does; to match Pen's export pixel for pixel, grow it to
whole pixels at the scale first (``PenRect/grownToWholePixels(at:)``). A viewport culler
or a dirty-rect pass wants the painted extent in canvas coordinates,
``PenLayoutEngine/canvasPaintedExtent(of:in:layoutRects:)``.

The context entry point draws in canvas coordinates, so a PDF page must be moved to the
frame's origin before it draws, or a frame anywhere but (0, 0) lands off its page and the
page comes out blank. ``PDFExporter/Page/init(frame:of:layoutRects:imageProvider:postIt:boxes:)`` is
that page, sized to the frame and positioned on it; `woodcase render --format pdf` and the
viewer's PDF export both build their pages with it.

## Supported Features

### Shapes
Rectangles (with per-corner radii), ellipses (with optional inner radius for donuts, and a start and sweep angle for arcs), regular polygons, lines, and arbitrary SVG paths. A path node's geometry is mapped onto its box either by stretching the geometry's tight bounding box to fill it (the default) or, when the node declares a ``PenViewBox``, by stretching that region onto the box — non-uniformly, with overflowing geometry drawn unclipped. See <doc:PenInteroperability> for the details.

An ellipse's angles are counter-clockwise from the right and *parametric*: the angle on the unit circle before it is stretched to the box, so on a wide ellipse a 30° cut does not run at 30° on screen. An arc with no `innerRadius` is a pie slice closed through the center. An arc *with* one is a single closed ring, as Pen draws it: the outer arc over the sweep, a straight cut along the end angle to the inner ellipse, the inner arc back over the same sweep, and a straight cut home — the inner ellipse is never drawn outside the sweep. `PenArcDonutTests` pins this against Pen's renders of `Fixtures/render-arc-donut.pen`.

### Fills
Solid colors, gradients (linear, radial, angular), mesh gradients, and image fills. Multiple fills layer bottom-to-top. Each fill can be independently enabled/disabled and have its own blend mode. Image fills are placed by their `mode` and cropped by their `transform` (format 2.20) through ``PenImagePlacement``, the one placement every renderer and emitter shares: `stretch` lays the crop box over the whole box, `cover` and `contain` give it the cropped image's aspect and scale it to cover or fit the box, centered, and the image is drawn through the crop into it. A missing mode is `cover` (an older file's paint is given an explicit `stretch` when it is read, so it draws as it did). Only `contain` clips to its crop box; `cover` first keeps its crop window inside the image, so it never shows past the image's edge, while `stretch` and `contain` show nothing there. **The crop's numbers are fractions of the image, never pixels:** `transform` maps the image's unit square onto the crop box's, so the pixel rect `(cx, cy, cw, ch)` of a `W × H` image is `[W/cw, 0, 0, H/ch, -cx/cw, -cy/ch]` in every mode. Write one with ``PenImageTransform/init(cropping:imageSize:)`` and read it back with ``PenImageTransform/cropRect(imageSize:)``, never by hand; `woodcase schema` prints the same formula beside the key. `stretch` and `contain` then show exactly that rect, and `cover` does in a box of its aspect ratio (its middle otherwise). Checked against Pen 1.2.15 through `scripts/pen-oracle` on 2026-10-23 (leaf `Rtjhr5`): two off-center rects of `uv-map.png` in all three modes, on a box of the rect's aspect and a square one, sampled at the node's corners in Pen's export, show the rect to within half an image pixel, and `woodcase shot` matches those exports at MAE 0.033–0.062 (`scripts/png-mae`); `PenImageCropRectTests` holds the placement to it. `PenImageCropSnapshotTests` pins all 48 boards of `render-image-crops.pen` — every mode on a wide and a tall box with no crop, the right half, a centered zoom, a window past the edge, one larger than the image, a shear and a quarter turn, plus an ellipse, an outer stroke and half opacity — against Pen 1.2.15's exports at MAE 0.002–0.076 (`swift test --filter PenImageCropSnapshotTests`, 2026-10-03; 1.9–23.8 on the cropped boards before). Images are provided via a caller-supplied ``PenRenderer/ImageProvider`` callback. An image the provider does not have — still downloading into the bundle, or missing — draws ``PenImageLoadingPlaceholder/color`` (`#80808033`, about `#E6E6E6` over white, lighter than ``FigmaImagePlaceholder``'s failed-download `#C4C4C4`) through the whole clip, with the fill's opacity and blend mode, so the layer's shape shows while it loads (Ben, 2026-10-21); RapidPro draws the same constant. An image fill naming no image still draws nothing. This is a kept divergence from Pen, which draws nothing for a missing image. For `.pen` files on disk, use ``PenRenderer/imageProvider(relativeTo:remote:)``: it resolves relative URLs against the file's parent directory and serves `http(s)` URLs from the cache ``RemoteImageResolver`` fills — see <doc:PenRemoteImages>. ``PenRenderer/fileImageProvider(relativeTo:)`` is the local-only half. A mesh gradient (``PenFill/PenMeshGradientFill``) is rasterized by the mesh core (<doc:PenMeshGradients>) at the context's device scale — at least 2x in a PDF, which therefore carries it as an image — and drawn over the node's box through its outline, with the fill's own opacity and blend mode. A mesh Pen would not draw (a missing field, or a count that is not `columns × rows`) draws nothing. A shader fill (``PenFill/PenShaderFill``) is preserved in the model but **never executed** — no GLSL runtime — so the renderer treats it as fully transparent. That is a gap, not a match: Pen runs the shader in its exporter — uniforms, `sampler2D` images, `@sdf`, `@backdrop`, `@time` as 0, on shapes, text and icons (`render-shader-fills.pen`, where CG scores MAE 11.7–159 per board with `shot` + `png-mae`; finding F1 of `project/2026-09-27-fidelity-gaps.md`). So Woodcase says so wherever it leaves one out: ``ShaderFills/diagnostic(under:)`` is one warning naming every node with an enabled shader, which `woodcase render` prints once per document and `woodcase shot` once for the node it draws; `woodcase lint` reports each shader (`shader-not-drawn`), and both code generators warn per node (<doc:PenCodeGen>).

A gradient is laid out in the node's *normalized* box, exactly as Pen lays it out: `center` and `size` are fractions of the box, and `rotation` turns the gradient counter-clockwise inside that unit square before the square is stretched to the box. So on a box that is not square a 45° linear gradient does not run at 45° on screen, and radial and angular gradients become ellipses; `size` scales the gradient's own axes before the rotation. A linear gradient runs bottom to top at rotation 0 and its `size.height` is its length; an angular gradient starts pointing up and sweeps clockwise; stops that do not reach 0 or 1 pad with the end colors. The findings are in `project/2026-09-26-gradient-geometry-and-per-side-strokes.md`. `PenFill.PenGradientFill.frameTransform(in:)` is that same map — Pen's one computation of a gradient's scale, rotation and center (``GradientGeometry/affineComponents``, in `CodeGen/Paint/`, shared with the code emitters) plus the final stretch to the node's box; it is not reimplemented in CoreGraphics terms.

A fill is drawn through two separate inputs. The **clip** — the node's outline and its fill rule — is where the fill shows; the **domain** — the node's layout box — is where the paint is laid out: where a gradient's stops land and where an image is stretched, filled or fitted. Pen lays every paint over the box whatever the outline inside it, so a hexagon, a triangle, a quarter-pie arc, a curve whose control points overshoot its box, or a `viewBox` path drawn inside its box all show the slice of the paint the whole box would show. Outlines with holes — an ellipse with an `innerRadius`, a path with `fillRule: evenodd` — are clipped with the even-odd rule, so every fill type, not only solid colors, draws through the ring and leaves the hole empty. Each fill is clipped on its own, so stacked, translucent and blended fills composite through the outline one at a time. `PenFillRenderer.renderFills(_:clip:fillRule:domain:in:imageProvider:)` is the one entry point; it also carries glyph outlines (text and icon paints, see *Text*) and stroke outlines (see Strokes below), with the node's box as the domain in every case. `PenFillDomainTests` pins it against Pen's renders; the findings are in `project/2026-09-26-fill-clip-and-domain.md`.

### Strokes
Uniform strokes honor `strokeAlignment` (inner, center — the default — or outer), width, linecap and linejoin. A stroke with no `strokeWidth` draws nothing on any kind of node, as Pen draws nothing (<doc:PenInteroperability>, *A Stroke With No Width*). A per-side `strokeWidth` on a frame, rectangle or browser node draws a band per side that honors `strokeAlignment` too: each band runs from `k·width` outside the edge to `(1 − k)·width` inside it, `k` being 0, ½ or 1 for inner, center and outer. Rounded corners follow Pen: the inner edge's corners are ellipses of radius `max(0, r − (1 − k)·width)` along each axis, and the outer edge's are circles of radius `r + k·m`, `m` the narrower adjacent width — except that when a centered stroke's half-width `m / 2` exceeds `r`, the outer corner's radius is `m / 2`. A per-side width on any other shape — an ellipse, a polygon, a path, a line — Pen draws as **one uniform stroke of the `top` width**, the other three sides ignored, and with no `top` it draws no stroke; `strokeAlignment`, the join and the cap apply as they do to any uniform stroke. `render-per-side-shapes.pen` pins it (`scripts/pen-oracle … --scale 2`, Pen 1.2.14): widths t12 r2 b6 l0 put an ellipse's ring 6 pt outside its box on every side, t2 r10 b4 l6 put it 1 pt outside, the inner and outer boards place the 12 pt ring wholly inside and outside the outline, an ellipse with no `top` draws nothing, and a line draws a 12 pt stroke; `PenPerSideShapesTests` holds all fourteen boards within MAE 0.5 (0.00–0.17). Pen's choice of `top` looks arbitrary and could change, which is why the fixture pins it; the rule lives in one place, ``PenStrokable/drawn(on:)``, which the renderer, the shadow silhouette and both code emitters call, and `woodcase lint` warns about such a width (`per-side-stroke-on-shape`, <doc:WoodcaseLint>). Until 2026-09-27 the renderer drew these widths as bands along the box clipped to the shape (MAE 14.5–15.6 against Pen on the `-top12` boards).

A stroke takes every paint a fill does — gradients, images, stacks, fill opacity and blend modes — through the same clip/domain seam: the stroke's **outline** is the clip and the node's **box** is the domain, for every alignment. The outline of a uniform stroke is the stroked path (`copy(strokingWithWidth:)`, twice the width for inner and outer strokes, cut to the shape or its complement); a per-side stroke's outline is its ring. So a gradient's stops sit on the node's edges and pad beyond them, and an image is placed over the box and draws nothing outside the placed image — an outer stroke painted with an uncropped `stretch` or `contain` image is invisible, and a `cover` image shows only where it overhangs the box, exactly as in Pen. A cropped `cover` or `stretch` image is not cut at its crop box either, so an outer stroke shows the image beyond the crop (`render-image-crops.pen`, board `cover-stroke-zoom`). A mesh stroke is the mesh core's raster through the same seam; no Pen reference pins it yet. A stroke that is one solid color with no blend mode is still drawn with `strokePath()`, pixel for pixel as before. `PenStrokeFillTests` pins it against Pen's renders; the findings are in `project/2026-09-26-stroke-paints.md`.

**Dashed strokes.** A node's dash is its lengths, alternating dash and gap in points, which a file writes in format 2.26's `strokeDash` and Pen draws (``PenStrokeDash``, read by ``PenNode/strokeDash``; <doc:PenMetadataNamespace>, *A dash is written natively*). Pen has no dash offset, so a stroke always starts at its pattern's beginning, and a retired `strokeDashOffset` a file holds is kept but ignored. A rectangle's or frame's dash is fitted to each side, as Pen draws format 2.25's `strokeDash` (``PenBoxDashes``, measured from Pen 0.3.22's exports of `render-stroke-dash.pen`, leaf jCIsgI): a side runs clockwise from the middle of one corner to the middle of the next — a square corner itself, a rounded one's arc midpoint — and holds the whole number of periods nearest its length, at least one, scaled to fill it, starting and ending halfway through the first dash (``PenStrokeDash/fittedDashes(along:)``; an odd count of lengths repeats twice per period). So each corner is the middle of one dash, which a uniform stroke draws as one subpath turning the corner with its join. The dashes run along the box's edge whatever the alignment, their ends square to it and radial on a rounded corner; a per-side stroke's band is cut by the same dashes (``PenStrokeRenderer/perSideRegion(widths:alignment:box:dash:)``, a Core Graphics boolean of the band and each side's dash regions within the quarter of the plane the box's diagonals give it). A box whose sides would hold more than ``PenStrokeDash/maximumFittedDashes`` dashes (4096, all four together) is not fitted: a uniform stroke is dashed continuously like any other shape, and a per-side band is drawn solid, on every target, so a file's dash of tiny lengths stays bounded. `PenStrokeDashSnapshotTests` gates every case against Pen's exports. Every other shape's dashes flow continuously round its outline from where SVG starts it and clockwise on screen (Ben's and the integrator's rulings, 2026-10-14): an ellipse at its rightmost point; a polygon at its first vertex — the top one — or, rounded, where that vertex's rounding ends; a path or a line in its own order. A solid paint is stroked with `setLineDash(phase:lengths:)` with a phase of 0, or a box's dashes stroked as they are; any other paint fills the outline of the path cut into its dashes (`copy(dashingWithPhase:lengths:)`, phase 0) and stroked, so a gradient or image stroke dashes too. A sharp start gets caps, not a join, as CoreGraphics draws any dashed path. A zero-area box's band has no sides, so a dash there is drawn solid, uniform or per side (Pen draws a sizeless frame's dashed stroke as a solid square, `scripts/pen-oracle`, 2026-12-05, leaf Kmk3NO; a box flat on one axis only is still fitted), and so is a dash no target can draw: more than 16 lengths, a negative length or all zeros — an edit refuses it and lint's `stroke-dash-ignored` names it in a file. `PenStrokeDashRenderTests` pins the fitted corners and sides, a painted and a per-side dash, and the starts and direction of the other shapes; the SVG export and the React and SwiftUI emitters draw the same dash (<doc:PenCodeGen>, <doc:PenSVGExport>).

### Script Nodes
A `script` node (``PenNode/ScriptData``) is a sized placeholder for a user-authored JavaScript file — Woodcase never runs it. The node still participates in layout like any other leaf, occupying the space its `width`/`height` declare, but the renderer draws nothing for it.

### Browser Nodes
A `browser` node (``PenNode/BrowserData``, new in Pen 2.19) embeds a live web page, and Pen draws a snapshot of it. Woodcase **never loads the page**: a render must not depend on the network, and no offline renderer could match a live snapshot anyway. The node lays out like a rectangle — its `width`/`height`, `fill_container` and `fit_content` behave exactly as a rectangle's do — and the renderer draws a quiet placeholder in its place:

- a light neutral fill (`#F4F4F5`), which is what casts the node's outer shadow;
- a 1pt `#D4D4D8` border inside the edge — replaced by the node's own stroke when it declares one;
- the URL as stored (Pen writes `https://example.com` as `example.com`), or `browser` when it has none, as an 11pt `#A1A1AA` label centered in the node and truncated with an ellipsis 12pt from each side.

All of it is clipped to the node's corner radius. The node's effects are drawn as on any other shape. A browser takes no fill in the format, so the placeholder fill is always drawn. These values are one public value, ``PenBrowserPlaceholder/Style/standard``, with the URL-or-`browser` rule as ``PenBrowserPlaceholder/Style/label(for:)``: a renderer that draws browsers itself (RapidPro does) reads them from there rather than keeping a copy. `PenBrowserRenderTests` pins the look with pixel probes and against `Fixtures/browser.png`, a reference Woodcase itself rendered — there is no Pen reference to hold it against.

### Notes
A `note` is drawn from its expansion, ``PenPostIt/expansion(of:width:height:style:measure:identityColor:body:)``, in the node's placement and opacity: shape parts through the renderer's own rectangle, ellipse and path code — mention pills, list bullets and checkboxes among them — text parts through ``PenTextLayout`` (``PenRenderer/draw(_:in:)``). A comment message (`woodcase.type: comment`) has no expansion and draws nothing; Penumbra draws comments. Both `render` overloads take a `postIt:` ``PenPostIt/DrawingOptions`` — the caller's chosen identity colors and the notes whose body it draws raw while they are edited (``PenPostIt/DrawingOptions/rawBodies``), each ``ActorColor`` and every body styled by default — passed whole to ``PenPostIt/expansion(of:width:height:style:measure:options:)``, and it reaches every note drawn, nested ones too (`PenRendererPostItOptionsTests`). The paper's shadows count in the node's painted extent. `PenPostItRenderTests` pins the look with pixel probes and against `Fixtures/postits.png`, Woodcase's own render — Pen draws notes its own way and cannot draw rich text. See <doc:PenPostItLook>.

### Connections

A `connection` (``PenNode/ConnectionData``) is drawn along its route from its source's anchor to its target's — the center of a node's box, or the middle of one of its edges — painted by the connection's own stroke as a `line` is: every paint a stroke takes, its width, cap and join, and the connection's opacity, always centered on the route (a connector has no inside for an alignment to cut against). With no stroke paint it draws nothing, as a line does. Its `x`, `y`, rotation and flips play no part; a connector is where its endpoints are. The endpoints are found in canvas coordinates, composed once per render by ``PenLayoutEngine/connectionEndpointRects(in:layoutRects:pageID:)`` — ``PenLayoutEngine/canvasRects(in:layoutRects:pageID:)`` with each expanded instance's root also keyed by its instance path — so an endpoint nested in a frame, inside a component instance by its `instance/child` path, or naming an instance itself by its `ref`'s id (`Chip`, rooted at `Chip/<component root id>` once expanded) or, for one in a slot fill, by its `instance/key` path (`Filled/Row1`), is found where it is drawn. A renderer that routes connections reads that table, not the plain canvas rects. A connection whose endpoint names no node draws nothing.

**Routing.** `kind.routing` (``PenNode/ConnectionData/Routing``) is `straight` — one segment, anchor to anchor, the default and what every file without the key draws — or `elbow`: an orthogonal route (``PenNode/ConnectionData/route(in:routing:)``) that leaves the source's side along its outward normal and enters the target's against its normal, every run horizontal or vertical. Facing sides meet in one step at the middle of the gap, or one straight run when they line up; sides facing the same way go out past the farther box and back; perpendicular sides take one corner when they can. A target behind its source is reached round the gap between the two boxes, or a 16-pt margin round the nearer side of both. It routes round the two endpoint boxes only, never round other nodes, and the same boxes always give the same points. A center anchor leaves toward the other end along the longer axis between them.

**Arrowheads.** `kind.startArrowhead` and `kind.endArrowhead` (``PenNode/ConnectionData/Arrowhead``) are `none` (the default), `triangle` (filled, its tip on the anchor), `chevron` (two stroked arms, set back so the stroked tip lands on the anchor) or `circle` (a filled disc touching the anchor), all in the stroke's paint and sized from its width `w`: a triangle or chevron is `3w + 8` long and half that wide either side of the line, a circle's radius is `1.5w + 3`. The line is cut back where an arrowhead covers its end, so a thick line never shows past a tip. A stroke of no width draws no arrowheads.

**In Pen.** Pen draws no connection, only the `path` a file stores it as: the same route and arrowheads, stroked and never filled, so a triangle shows there as the chevron of the same size and a circle as a ring (``PenNode/ConnectionData/Drawing/strokedOutline``, ``PenNode/ConnectionData/Style/penOutlineStyle``; <doc:PenEngine>, *A file stores a connection as a path*).

**One geometry for every renderer.** ``PenNode/ConnectionData/Drawing`` (from ``PenNode/connectionDrawing(in:)``) is everything a connection paints — the route, the cut line, each arrowhead's ``PenNode/ConnectionData/Arrowhead/Shape``, the stroke's width, cap and join, and the box its paint is laid over (``PenNode/ConnectionData/Drawing/paintDomain``, the route's bounds). The CG renderer draws from it, and RapidPro is to draw the same points rather than re-derive them. It also gives an editor the connection's hit test on its stroke band (``PenNode/ConnectionData/Drawing/contains(_:tolerance:)``, and ``PenLayoutEngine/connectionBandContains(_:of:canvasRects:tolerance:)`` with the stroke gate) and its painted extent (``PenLayoutEngine/connectionPaintedExtent(of:canvasRects:)``), which ``PenLayoutEngine/paintedExtent(of:rect:layoutRects:)`` cannot measure from a connection's layout rect.

**In a render of one subtree.** A connection is a top-level node of its own, so a render of one frame would never reach it. ``PenRenderer/render(_:layoutRects:size:scale:colorSpace:rootNodeID:pageID:overrides:imageProvider:postIt:)`` and ``PenRenderer/render(_:layoutRects:into:rootNodeID:pageID:overrides:imageProvider:postIt:)`` with a root draw, over the subtree, every top-level connection whose two anchors fall inside the picture — `render`'s pages, `woodcase shot`'s node and a PDF page all show the connectors between their cards. One that leaves the picture is not drawn.

There is no Pen rendering to match. Pen 1.2.14's validator accepts a connection, but neither Pen's desktop app nor its headless engine loads one: both drop the node when they open the file. `PenConnectionRenderTests` and `ConnectionStyleRenderTests` pin Woodcase's drawing with pixel probes; `Tests/WoodcaseTests/Fixtures/connectors-routes.pen` exercises every routing and arrowhead for a renderer to match. The React emitter writes nothing for a connection: Pen allows one only between artboards at the top level, where no component or page markup reaches.

### Text
Text content is a string or a `$variable`; font, color and decorations are node-level properties. Horizontal alignment (left, center, right, justify) and vertical alignment (top, middle, bottom). Styled runs were removed from the format in 2.17 — a legacy document's runs are flattened into one string by ``PenRichTextMigrationRule``. Woodcase brings them back beside `content`, not in it: a text node's ``PenTextSpans`` style ranges of its plain string, and every step below sets, measures and draws them — see <doc:PenRichText>.

**One style, one builder.** A text node's optional style properties — or a note's, which carry the same ``PenTextStyleProperties`` — become a ``PenTextStyle`` — family, size, CSS weight, italic, letter spacing, line height, alignment and decorations — with every default decided there once: SF Pro 16, regular, upright, the font's natural line height, top-left, undecorated. That default is authoritative; another renderer that sets an unstyled text in a different face (RapidPro's Inter 14 was one) has a parity bug. ``PenTextStyle/attributedString(_:runs:indents:for:)`` is the one place a text's Core Text string is built: the CG renderer, a text's ink bounds and ``PenTextMeasurer/measure(_:fontFamily:fontSize:fontWeight:fontStyle:letterSpacing:lineHeight:maxWidth:runs:indents:)`` all build through it, so the font, kern and line pitch drawn are the ones measured (`PenTextBuilderSourceTests` fails on a second `CFAttributedStringCreate` in the library). It builds for one of two purposes: `.drawing(color:)` adds the glyph color and each line's horizontal alignment; `.sizing` leaves both out, because a frame stretches a justified paragraph to the width it is handed and measuring with alignment could move a measured size. The result, ``PenStyledText``, carries the string with its resolved font, pitch and first baseline. Strikethrough, which Core Text does not draw, is marked with ``PenTextRenderer/strikethroughKey`` and filled by ``PenTextRenderer/drawStrikethrough(lines:in:)``, public with the bar's geometry (``PenTextRenderer/strikethroughBar(x:width:baseline:font:)``) so another renderer draws the same bar: as thick as the run's font draws its underline, with its edges snapped to whole device pixels, so the two decorations weigh the same, as in Core Text and browsers (leaf `SAZYxd`). A text in a fixed-width-height box is not clipped to it: overflow draws, as in Pen's exports.

**Lines are placed as Pen places them.** Core Text breaks the text into lines and aligns each horizontally; ``PenTextLines`` then puts every line one pitch below the last (the pitch layout measures, ``PenTextMeasurer/linePitch(lineHeight:fontSize:font:)``), its first baseline at ``PenTextMeasurer/firstBaseline(of:lineHeight:pitch:)`` — or, on a line holding a run in a larger face, in a taller band (``PenTextLines/Band``, <doc:PenRichText>). Under an explicit `lineHeight` Pen follows CSS: the difference between the pitch and the font's ascent plus descent is split equally above and below the glyphs (half-leading), negative when lines are tighter than the font, and the baseline lands on a whole point. A natural line keeps its baseline at the rounded ascent. Core Text's own placement under a fixed line height put the whole difference on one side, so tight lines sat up to 1.5 pt high. The lines are laid out in a path taller than any text, so a line that overflows a fixed-height box is still drawn, as Pen draws it, and a box is typeset once per draw. `PenTextLineHeightTests` pins the placement against Pen's exports of `render-text-line-height.pen` and `text-line-height-rounding.pen`, line by line. ``PenTextLines`` is public so that another renderer places its lines by the same rule rather than a copy of it: ``PenTextLines/init(_:width:font:fontSize:lineHeight:)`` takes the styled string, the wrapping width, the resolved font and the node's `lineHeight`, and ``PenTextLines/placed(inBoxOfHeight:)`` hands back each line with its baseline origin. RapidPro's `TextRasterizer` draws through it.

**One layout call places the lines in the box.** ``PenTextLayout`` builds the string, breaks it and decides where the block of lines sits in the node's box — at its top, centered, or flush with its bottom, the block's height (line count × pitch, or its lines' bands where runs change the size) rounded up to a whole point — and hands back each line's origin (``PenTextLayout/placed``) with the y-down map to draw it through (``PenTextLayout/textSpace``). The CG renderer, a text's ink bounds (``PenTextLayout/inkBounds``) and a text's shadow silhouette all go through it, and that vertical offset exists nowhere else in the library (`PenTextLayoutSourceTests`); RapidPro's rasterizer is to adopt it in place of its own copy. Moving the renderer and ink measurement onto it left all 170 renders of the text fixtures pixel-identical and all 145 text ink bounds unchanged (a temporary before/after dump, leaf `FVLEsK`). An editor reads carets, hit-tests and selections from the same layout: see <doc:PenTextLayoutForEditors>.

**A text node takes every paint a shape takes.** Pen paints text with gradients, images and stacks of fills, each laid over the text node's *box* — not the glyphs' ink, not each line — and shown only where the glyphs are: a vertical ramp runs once down a whole paragraph, and every line of ragged text shares one horizontal ramp. Woodcase draws text two ways from one Core Text layout:

- **No enabled paint** — no `fill`, an empty list, or only disabled fills — draws nothing, text and icons alike, as Pen draws them. A solid whose color does not parse (an invalid hex, an unresolved `$variable`) is still an enabled paint and draws black, as Pen's does; a fully transparent solid draws nothing because it is transparent. `PenUnfilledTextPaintTests` pins every shape against Pen's exports of `render-text-unfilled.pen`.
- **A lone solid color** goes to Core Text, which draws each placed line (`CTLineDraw`).
- **Anything else** — a gradient, an image, two or more fills, a solid with a blend mode — is drawn through the union of the glyph outlines (``PenGlyphOutlines``, built from the same placed lines, flipped into the node's y-down space) with `PenFillRenderer`, the node's box as the domain. Each fill is clipped on its own, so stacks, opacity and blend modes composite through the glyph coverage one at a time, as on a shape. Underline and strikethrough bars are unioned into the outline and take the paint too. Glyphs from a color font (emoji) have no outline; they are drawn by Core Text in their own colors.

Which of the three a node's fills take is ``PenGlyphPaint``, public with ``PenGlyphOutlines`` so that another renderer follows the same rule and paints through the same outlines rather than copies of them: `PenGlyphPaint(fills:)` answers `.nothing`, `.solid` with the color Core Text is handed (black for a solid that does not parse), or `.glyphOutlines`. RapidPro's text rasterizer draws by both, and paints the outlines with its path rasterizer's paint.

The outline route rasterizes the same glyphs slightly lighter than Core Text does, at identical positions, which is why the lone solid keeps Core Text. Because the paint is a clip plus a `CGShading`, a PDF export keeps gradient text as a vector shading. Animation overrides (``NodeOverrides/fills``) paint text and icons as they paint shapes. A mesh fill on text takes the same route: the mesh core's raster, laid over the node's box and shown through the glyphs. A shader fill draws nothing, as on shapes. That is a gap, not a match: Pen runs the shader, on text too (a solid-red shader drew red glyphs and a red icon in Pen, probed 2026-09-27, leaf PRFPX5). No Pen reference pins mesh-on-text yet. `PenTextPaintTests` and `PenTextPaintRouteTests` pin it against Pen's renders in `render-text-fills.pen`; the findings are in `project/2026-09-26-text-and-stroke-fills.md`.

**Resolving a font is a trip out of the process.** ``PenTextMeasurer`` turns a family
name into a `CTFont` through Core Text's font registry, and that registry lives in
`fontd`: `CTFontCreateWithFontDescriptor` sends a *synchronous* XPC message and blocks
the calling thread on the reply, with no timeout. Two consequences shape the code.
``FontResolutionCache`` answers a repeat resolution without going out at all — which is
why it exists, and why it is invalidated wholesale whenever fonts are registered
(``PenFontRegistry``). And every call that does go out passes through
``FontRegistryGate``, one at a time — **typesetting included**: Core Text's framesetter
and typesetter go to `fontd` by themselves, for a font's properties the first time it
shapes with it and for a fallback face when a font lacks a character. Under load, a
process with several such calls in flight has waited forever on a reply `fontd` never
sent, with `fontd` itself idle; one at a time, it has not
(`project/2026-10-20-fontd-wedge-and-the-layout-gate.md`). Text layout within one process
is therefore serialized. The earlier reading — that the cooperative pool ran out of
threads (`project/2026-08-30-suite-stability.md`) — was wrong: an XPC reply needs no pool
thread.

### Icon Fonts
Icon font nodes are rendered as single Unicode glyphs using Core Text. Woodcase bundles six icon font families — Lucide, Feather, Phosphor, and Material Symbols (Outlined, Rounded, Sharp) — which are automatically registered with CoreText on first use via ``PenIconFontRegistry``. Material Symbols variable-weight fonts support the `wght` OpenType variation axis. Users can register additional icon font families via ``PenIconFontRegistry/register(family:fontName:mapping:)``. The glyph is placed as Pen places it, by the font's metrics rather than its ink: its advance centered across the box and its line box centered down it (<doc:PenIconFonts> has the rule and its evidence). An icon's fills paint its glyph exactly as a text node's paint its glyphs, over the icon's box: a gradient on a 120-point icon runs edge to edge of those 120 points, whatever the glyph's ink.

### Effects
Outer shadows, inner shadows, layer blur and background blur; any number of them on one node. A shader effect (``PenEffect/PenShaderEffect``, format 2.21) — a fragment shader Pen runs over the drawn node, its children and its earlier effects, drawing its output in place of the node — is preserved but **never run**: the node draws unprocessed, exactly as without the effect, on every target (`PenShaderEffectTargetTests`). Like a shader fill, an enabled one is named by ``ShaderFills/diagnostic(under:)`` and reported by `woodcase lint` (`shader-not-drawn`); a disabled one is not. Format 2.19 has no shadow spread, and no Pen ever drew one; a node's spreads live in `metadata.woodcase.shadowSpread` (``PenShadowSpread``), where a file older than 2.19 moves its own, and its inner shadows become outer ones — see <doc:PenEngine>, *Shadows before 2.19*. **A spread grows the shape a shadow is cast by**, as CSS's `box-shadow` spread: an outer shadow is cast by a closed shape's silhouette grown by the spread on every side (sharp corners stay sharp, rounded ones round out), and still knocked out under the ungrown silhouette; an inner shadow's cut-out shape is shrunk by it, so the shadow reaches further in; a negative spread does the reverse (`PenShadowSpreadRenderTests`). A text's and an icon's silhouettes, and a frame's or a group's descendants, are drawn, not paths, and cast without spread. A stale entry — made for a shadow the node no longer has at its place — is ignored (``PenNode/shadowSpread(forEffect:)``). `PenShadowSnapshotTests` and `PenBlurSnapshotTests` pin all of this against Pen's exports of `render-shadows.pen` (pen CLI 0.3.13) and `render-background-blur.pen` (Pen 1.2.14) at 1x and 2x; the behaviors are unit-tested in `PenShadowFidelityTests` and `PenBackgroundBlurFidelityTests`.

**Shadows.** A shadow's `blur` is twice its Gaussian's sigma, in points. Pen paints a node's outer shadows first, then its fills, then its inner shadows, then its stroke, then its children — so an inner shadow sits *under* the stroke and the children. **Every** shadow in the `effect` array is drawn, in array order, each composited with its own `blendMode`. An outer shadow is cast by the node's **rendered content**, each paint drawn opaque — Pen CLI 0.3.13's rule, which Ben ruled on 2026-10-23 to follow (`render-content-shadows.pen`, `PenContentShadowSnapshotTests`): a fill that paints covers the shape whatever its alpha (a quarter-transparent fill casts a full-strength shadow), while a disabled or fully transparent fill covers nothing (``PenFills/hasVisiblePaint``); a stroke that paints covers its band, outside, across or inside the outline as it is aligned, so a fill-less stroked frame or rectangle casts a ring; a line casts its stroke (`render-stroke-shadows.pen`, `line-diagonal` and `line-flat`); text and icons cast their glyphs'. **A frame's children cast with it**, clipped to it when it clips, so a frame with no fill casts its children's shadows and not its box (`render-shadows.pen`, `outer-frame-children`). Pen 1.2.16 (CLI 0.3.11) cast a frame's box, fill or no fill, its children nothing and a line nothing; Woodcase followed it until leaf `LB02SZ` (`project/2026-10-23-pen-cli-0.3.13.md`). The shadow never shows *through* the content — it is knocked out under the same silhouette, so a translucent fill shows what is behind the node and a stroked frame's shadow shows inside its ring. A group, which has no shape of its own, casts its shadows from the combined silhouette of its descendants: each counts as it would for its own shadow, a frame with its children, and neither a child's opacity nor its own shadow counts. A frame's or group's whole silhouette is drawn into an offscreen mask and cast as one image (`PenSilhouetteMask`): an outer shadow draws its silhouette outside the context's clip, where a clipping frame's descendants could not be cut to it, and pieces drawn one by one would each cast a shadow, darker where they meet than the one shadow Pen casts from their union. The SVG export casts the same silhouette — its own paint and its descendants', one filtered group, cut where a frame clips, a spread growing only the node's own path (<doc:PenSVGExport>; leaf `Fq1RBB`); the SwiftUI emitter follows the whole rule, casting a frame's or group's shadow from an inked copy of it unless a filled frame provably covers its content (<doc:PenCodeGen>, leaf `guwOmM`); React casts a box's shadow as a `box-shadow` where its fill paints and its content stays inside it, and as `drop-shadow()`s of its content elsewhere (<doc:PenCodeGen>, *Outer shadows cast from content*). A group's inner shadow falls inside that combined silhouette and, unlike a shape's, *over* its children — they are the group's only content (`render-group-shadows.pen`). **A shadow turns and flips with its node**, ancestors' turns included: a `0, 24` shadow on a node turned 90° falls on its right edge, at 180° above it, and a `flipY` sends it up — outer and inner alike, on shapes, frames, groups, text and icons (Pen's headless preview, pen CLI 0.3.11, 2026-10-15; `PenShadowTurnTests`). CoreGraphics casts a shadow in the context's base space, untouched by the CTM, so `PenEffectRenderer` carries the offset through the CTM's linear part — turn, flips, scale — before handing it to `setShadow`; the blur is scaled by the CTM's scale alone. Before leaf `u7pRBs` the offset was only scaled, so every shadow fell straight down the screen whatever the node's turn. Inner shadows use the inverted-path technique (clip to the shape, fill the shape's complement with a CoreGraphics shadow); a group's inverted silhouette is drawn rather than built as a path, cast as one layer, and kept only where the silhouette covers. A text's inner shadow falls inside its glyphs, over its fill, the same way: the glyphs are drawn in opaque ink as the silhouette, so a translucent fill, or none at all, still shows the shadow at full strength, as Pen draws it (`render-text-shadows.pen`, pinned at 1x and 2x by `PenTextShadowSnapshotTests`). Before, the renderer drew no inner shadow on text at all. An icon's inner shadow falls inside its glyph the same way (`render-inner-shadow-shapes.pen`, the `icon-*` boards; before leaf `4fZZ38` the renderer drew none). A shape's inner shadow is clipped with the shape's own fill rule, so a ring's hole casts into the ring rather than filling black (`donut`, 19.971 → 0.393). A flat line's stroke paint is laid over the stroke's band, not the zero-height box, which drew nothing (`render-painted-lines.pen`); the editor collapses a ramp across the line there, a kept divergence (<doc:PenInteroperability>).

**Blur.** Layer blur and background blur are Gaussians of sigma `radius / 2` points — `radius · scale / 2` pixels, so a blur looks the same at every render scale — applied to the **encoded** sRGB values, as Pen blurs, not to linear light. Both are CPU convolutions through Accelerate (`PenGaussianBlur`). They used to go through Core Image, which renders through Metal even when asked for its software renderer: wherever no GPU is reachable — the Claude Code Bash sandbox, a headless VM — every blur silently did nothing.

At a 4 px sigma (radius 8 at 1x) Pen's own blur is measurably wider than the Gaussian it names — its export fits sigma 4.24 px — so a blurred edge there differs from Pen's by up to 5/255; at every other sigma measured it is within 3/255. Woodcase keeps the exact Gaussian.

**Background blur** replaces the pixels inside the node's shape with the blurred backdrop: what the canvas already holds under the node, in any ancestor. Only the node's region is captured — its device bounds plus the three sigmas of kernel that reach into it — clamped at the capture's edges. It is drawn clipped to the node's shape, so corner radii, ellipses, paths and ancestor clips hold, and nested background blurs work. A node with **no visible fill** — none, or all disabled, fully transparent or at opacity 0 (``PenFills/hasVisiblePaint``) — shows no blur, as in Pen and Figma; `#FFFFFF01` is enough. It needs a bitmap context: on a PDF there are no pixels to blur, and the node draws without it.

> Known deliberate difference from Pen 1.2.14: Pen draws **no** background blur on a node whose opacity is below 1 (its opacity layer is pushed before the backdrop is read, so the blur reads an empty layer). That is a Pen bug (Ben's ruling, 2026-09-26), and Woodcase does not copy it: a translucent node's background blur is drawn inside its opacity layer like the rest of the node.

### Transforms
Rotation (counter-clockwise degrees) and horizontal/vertical flip, applied around each node's center point.

Pen turns and flips a node about its `x`/`y` anchor, flipping first. The renderer
gets the same picture by turning about the center, because of what the layout rect
holds: the bounds of the turned box, and — for a node placed by its own coordinates
(a root, a child of a `layout: "none"` frame or a group, an absolute child) — at the
place the anchor turn puts them (<doc:PenEngine>, *Absolute containers and
`fit_content`*). `PenRenderer.enter` draws the node's unturned box centered in those
bounds and turns it about that center; the center of the turned box is the same
point either way. The unturned size is not in the bounds — at an odd multiple of
45° every box whose sides add up to the same length turns to the same square — so
the layout, which sized the node before it turned it, carries it on the rect
(``PenRect/unturnedSize``), and ``PenLayoutEngine/unturnedBox(of:rect:layoutRects:)``
reads it there. An animation's size override is the node's own size: a turned node
is drawn at it, in bounds grown to it turned. (Until leaf `rkYhcz`, 2026-09-27, the
renderer solved the size back from the bounds, and laid the node out again alone
where they could not answer.) Before that, only a node fixed on both axes was drawn at its own size — a
turned auto-sized text was drawn into its bounds — and the layout pinned the bounds'
corner at the anchor, so turned free nodes drew up to 20 pt off Pen
(`render-rotated-free`, `render-text-fills`' `txt-rotated`: MAE 2.6–7.3, now
0.02–0.14; `PenTransformedFreeTests`, leaf `nAuBKh`).

A `group` has no box of its own: its `x`/`y` is the anchor its children are placed
from, and its box is their union
(``PenLayoutEngine/unturnedBox(of:rect:layoutRects:)``), which need
not start at the anchor. `PenRenderer.enter` draws that box centered in the group's
rect and turned about its center like any node's, then moves the context to the
anchor, so the children land at their own rects; the returned draw rect is the box,
measured from the anchor (a layer blur's buffer and a group's shadow bounds take it
as it is). For a group placed by its own `x`/`y` this is the same picture as turning
about the anchor, which the format's editor bakes rotation into: the `blur2`
fixture's group at `(-111.425, 100)` is the local origin of a 299×299 group at
`(-49.5, -49.5)` swung 45° about its own center, and replaying it reproduces that
editor's PNG. In a flex flow the union is centered in the group's slot
(`render-free-groups.pen`, `PenFreeGroupTests`).

> **Correction, 2026-09-27 (leaf `cqBw2i`):** this section used to call a group "the
> one exception", pivoting at the origin of its layout rect, which the layout pinned at
> the anchor. That drew free groups right, but a group in a flex flow was placed with its
> anchor at the slot's corner rather than its union there (MAE 2.55, 5.53 turned), and a
> blurred group lost what reached left of or above its anchor (1.46). See
> <doc:PenEngine>, *Absolute containers and `fit_content`*.

### Compositing
A node below opacity 1 or at a blend mode is **one isolated group**, as CSS's `mix-blend-mode` and Figma blend one: its paints, effects and children are drawn at the normal blend and full alpha onto a transparent layer — each paint keeping its own blend inside — and the layer is then blended with what lies beneath at the node's mode and opacity (integrator's ruling, 2026-10-20). A node of one paint therefore draws as that paint at the node's mode; the node's mode wins over the paint's own. Before, a blended node set its mode on the graphics state, so each child blended on its own with everything under it, siblings included, and below opacity 1 the mode applied inside the layer and never reached the backdrop (`PenRendererGroupBlendTests`, RapidPro's `group-blend.pen`: 4.2–13.9 MAE against the composed oracle before, 0.000 after). Node-level blend mode is Woodcase's own: Pen's format has a blend mode only on paints and shadows, and Pen drops a node's top-level `blendMode` on load, so the node's is stored in `metadata.woodcase.blendMode` and read through ``PenNode/blendMode`` (leaf TesTbK; <doc:PenInteroperability>, *A Node's Blend Mode Lives in Metadata*). Pen does isolate a node below opacity 1: a paint's blend inside it never reaches the backdrop (pen CLI, 2026-10-20).

**A paint's blend mode stays within its node** (Ben's "reading 1" ruling, 2026-10-20; Penumbra `project/2026-10-14-feature-enhancements-plan.md` §5 item 11). A fill or stroke paint at a blend mode blends only with the paints beneath it on the same node — its fills bottom to top, then its stroke's paints (`PenPaintStack`) — and when any of them blends, the node's paints are drawn as one isolated group, opened after its outer shadows and closed before its children, that composites onto the backdrop at the normal blend. So a paint never blends with what lies behind its node; only the node's own blend mode reaches the backdrop. This is CSS's model: `background-blend-mode` layers "must not blend with the content that is behind the element", while `mix-blend-mode` on the element does. The inner shadows drawn between the fills and the stroke, and a text's or icon's glyph inner shadows, are inside the group; the outer shadows, a background blur and the children are not. The group is a per-pixel layer when a paint or inner shadow inside blends per pixel (below), and a Core Graphics transparency layer otherwise. **This departs from Pen**, whose renderer blends a paint with whatever lies behind the node: over a red rectangle, a rectangle whose only fill is blue at multiply draws black in the pen CLI and blue here; yellow then blue at multiply draws black in both (`paint-blend.pen` and `paint-blend-pen-preview.png` in the test fixtures, Penumbra's session-40 evidence; `PenRendererPaintIsolationTests`). Before this ruling Woodcase matched Pen. A blended paint lowest in its stack — the case where the two differ — is reported by the `paint-blend-lowest` lint, whose fix moves the blend to the node (<doc:WoodcaseLint>).

Every blend mode follows W3C Compositing and Blending Level 1 (``PenBlendMode/composite(source:over:)``), over translucent backdrops and from translucent sources alike; linear burn and linear dodge are Photoshop's `max(0, Cb + Cs − 1)` and `min(1, Cb + Cs)` — Ben's ruling of 2026-10-20 (Penumbra `project/2026-10-14-feature-enhancements-plan.md` §5 item 9). Core Graphics draws darken, multiply, lighten, screen, overlay, hard light, difference and exclusion by W3C's formula at any alpha, so those go through it (``PenBlendMode/Compositing``). It does not draw the rest exactly — soft light is its own formula, color dodge and burn ignore a translucent source's alpha in the blend, plus-darker and plus-lighter are Porter–Duff plus operators that sum the alphas, and the non-separable modes are a few steps off — so those **composite per pixel** (`PenBlendLayer`): the renderer copies the bitmap under the region the drawing can reach, clears it, draws the paint, shadow or node there at the normal blend, and blends it over the copy itself. A Core Graphics transparency layer hides its pixels until it ends, so a node whose group holds a per-pixel blend anywhere inside opens its own group per pixel too. It needs an 8-bit RGB bitmap; on a PDF, or another pixel format, those modes fall back to Core Graphics' nearest (``PenBlendMode/cgBlendMode``), as they all drew before. Measured against the pen CLI (2026-10-20, `#3366FF` over `#E6994D`): soft light `#D88D8C` (was `#D88D83`), color dodge over a 40% backdrop red 133 (was 146), a dark-backdrop soft light, a translucent color burn and the non-separable modes all match Pen to a step. Pen draws linear burn as multiply and linear dodge as a plus operator (alpha 230 where W3C's is 179); both are differences the ruling keeps.

## Animation Overrides

``NodeOverrides`` enables keyframe animation without Woodcase knowing about timelines or keyframes. The consuming app interpolates property values at a given time `t`, builds a `[String: NodeOverrides]` dictionary keyed by node ID, and passes it to the renderer. Overridable properties include position, size, rotation, opacity, enabled state, and fills.

```swift
let overrides: [String: NodeOverrides] = [
    "title": NodeOverrides(opacity: 0.5, y: 10),
    "background": NodeOverrides(fills: .single(.shorthand("#000000"))),
]
let image = PenRenderer.render(document, layoutRects: rects, size: size, overrides: overrides)
```

## Subtree Rendering

The `rootNodeID` parameter scopes rendering to a single node and its descendants. This enables layer-based compositing for animated titles, where different components (background, text, decorations) enter and exit on separate timelines.

When using `render() → CGImage`, coordinates are translated so the subtree renders at the origin. When using `render(into:)`, the node draws at its layout position and the caller manages coordinate translation.

```swift
// Render just the title layer
let titleImage = PenRenderer.render(
    document, layoutRects: rects,
    size: titleSize, rootNodeID: "title-frame-id"
)
```

### A selection across parents

To draw several nodes under different parents, each where the canvas draws it — through its
ancestors' placements and clips, without their paint — use
``PenRenderer/render(_:layoutRects:rootNodeIDs:bounds:scale:colorSpace:imageProvider:postIt:)``,
which frames a canvas region rather than one node. ``SVGExporter`` draws the same selection
as an SVG; see <doc:PenSVGExport>.

## A document's boards, in one call

A board is a top-level frame of any page: ``PenBoardSelection/all`` draws them page by page, ``PenBoardSelection/first`` the first page's first, and each board draws with its own page's connections. A picture is always of one page — see <doc:PenEngine>, *Pages share coordinates*.

``PenBoardRenderer`` is the whole offscreen pipeline from a document to pictures of its boards — the one `woodcase render`, an app's export and print, and a Quick Look extension share, so none of them reassembles it. ``PenBoardSource`` is the document: read from a `.pen` file or a `.umbra` bundle (``PenBoardSource/read(at:theme:diagnostics:fonts:isolation:)``), or an open ``EditableDocument``'s current state, unsaved edits included (``PenBoardSource/init(_:documentURL:theme:)``). ``PenBoardRenderer/prepare(_:boards:options:diagnostics:isolation:)`` resolves its variables under a theme, prepares its fonts and images, lays it out and returns a ``PenBoardScene``, which draws the chosen boards as PNG, one multi-page PDF, or an SVG per board:

```swift
let source = try await PenBoardSource.read(at: url)
let options = PenBoardRenderOptions(network: .offline, fonts: fonts, images: images)
let thumbnail = try await PenBoardRenderer.prepare(source, boards: .first, options: options)
    .png(scale: 1).first?.data
let preview = try await PenBoardRenderer.prepare(source, boards: .all, options: options).pdf()
```

- **Which boards** — ``PenBoardSelection``: every board, a set by id, or the first in reading order (top row first, then left to right; the case documents the rule). A board is a top-level frame. Only the chosen boards are settled: the document is cut to them and its top-level connections before it is resolved and laid out, since one top-level frame's layout never depends on another's, so a thumbnail of a large document pays for one board. On Penumbra's perf board (`perf-large.pen`, eight 1200×1000 artboards, 2,464 nodes, its images on disk), offline at scale 1, settling and drawing the first board took a median 92 ms, settling the whole document and drawing that one board 181 ms, and every board 767 ms; reading and expanding the file, which every path pays first, 132 ms (`swift run -c release WoodcaseBench board-render ../Penumbra/.derived/perf-board/perf-large.pen`, 5 runs each, load average 20–23, 2026-10-30, leaf NNocVP).
- **Which theme** — ``PenBoardRenderOptions/theme``: a combination (``ThemeCombination``) draws under it and keeps only the boards it allows, as `render` does per combination; `nil` draws the document as the canvas shows it, every board under its own pins. The source is expanded before the renderer resolves, so a caller that draws under a theme builds the source under it too (`theme:` on the source's initializer and `read`; ``PenBoardSource/perCombination(of:documentURL:pins:)`` makes one per combination, all at once; ``PenBoardSource/Combinations`` expands each on request, so `render` keeps one alive at a time), or an instance of a variants set that writes no position is placed under the default theme. The same goes for fonts: an expansion places such an instance from the faces registered when it ran, so a caller that downloads fonts after expanding asks ``PenBoardSource/Combinations/source(under:preparing:isolation:)`` to prepare them between two expansions (`woodcase render` does; `shot` and the viewer expand again when a download moved the font registry).
- **The network** — ``PenNetworkAccess``: `.online` downloads missing Google Fonts faces, remote declared fonts and remote images first; `.offline` never reaches the network, for a sandboxed caller, and draws a missing family in the fallback font and a missing image as the loading gray. Every caller names its font and image resolvers — ``GoogleFontResolver/shared`` and ``RemoteImageResolver/shared`` for `$WOODCASE_HOME`, or a sandboxed extension's own over caches in its container.
- **The framing** — a board is drawn on its layout rect, as `render` and Pen's export frame one. ``PenBoardScene`` holds exactly what an editor's pipeline run already has — the expanded, resolved document, its layout, the image provider and the post-it options — so an app can build one from its own run, and its export of a board draws through the same renderer as its copy of a selection.

## PDF for print

A print shop wants more than a page size. ``PDFExporter/PageBoxes`` gives a page its trim, bleed and art boxes, and ``PDFExporter/DocumentOptions`` gives the document a title, an output intent (``PDFExporter/OutputIntent``: the printing condition's ICC profile and name) and a PDF/X marker. All of it is optional and off by default. A board's PDF takes them from ``PenBoardScene/pdf(options:boxes:)``, which asks for each board's boxes:

```swift
let profile = try Data(contentsOf: printerProfileURL)
let options = PDFExporter.DocumentOptions(
    title: "Train Book",
    outputIntent: PDFExporter.OutputIntent(
        iccProfile: profile, outputConditionIdentifier: "Blurb", info: "Blurb CMYK"
    ),
    pdfxVersion: .x3_2002, trapped: .false
)
// A 495-pt page with 9 pt of bleed on the top, bottom and outside edge.
let pdf = try scene.pdf(options: options) { board in
    let isLeft = board.name?.hasPrefix("L") == true
    return PDFExporter.PageBoxes(
        trimBox: CGRect(x: isLeft ? 9 : 0, y: 9, width: 486, height: 477),
        bleedBox: CGRect(x: 0, y: 0, width: 495, height: 495)
    )
}
```

A box is given from the page's top left, the space the page draws in and the layout answers in, and the exporter flips it into PDF's bottom-left space. The exporter writes the boxes it is given and checks nothing about them: PDF expects each inside the media box and the trim inside the bleed. ``PDFExporter/Page/init(width:height:boxes:render:)`` and ``PenBoardScene/pdfPages(boxes:)`` take the same boxes for a caller that assembles its own pages.

**What Quartz writes, and what it doesn't.** Read back from a file written on macOS 27.0.1 (`PDFExporterOutputIntentTests`; `pdfinfo -box` from Poppler, 2026-12-05, leaf wiR2hz):

- The header is always `%PDF-1.3`, the base PDF/X-3:2002 requires. A fill at 50% alpha still comes out as an `ExtGState` with `/ca 0.5` in a PDF 1.3 file, with nothing else changed. A transparency layer — what the renderer draws for a node whose opacity is below 1 — is different: Quartz writes it as a transparency group and adds `/Version /1.4` to the catalog, which overrides the header.
- The output intent lands in the catalog's `/OutputIntents` as `/S /GTS_PDFX` with `/OutputConditionIdentifier`, `/Info` and the profile embedded unchanged as `/DestOutputProfile`. `/OutputCondition` and `/RegistryName` are written when given.
- Quartz knows the marker: given an output intent *and* `GTS_PDFXVersion` `PDF/X-3:2002`, it gives each page with no trim box of its own one equal to its media box, since PDF/X requires a trim or art box (neither alone does, nor another version string). A page with an art box and no trim box gets none, and a page given both loses its art box, as PDF/X allows one or the other.
- Quartz drops the marker on a transparency layer: from the first page that draws one, it writes neither `GTS_PDFXVersion` nor `Trapped` into the info and gives no later page the implied trim box, while the output intent stays (`transparencyLayerDropsMarker`). The export does not fail; the file is quietly no longer PDF/X. An alpha fill alone does not trip this, so a marked file can still carry `/ca` transparency.
- `GTS_PDFXVersion` and `Trapped` have no `kCGPDFContext` constant, but given as keys of the context's auxiliary dictionary beside an output intent, Quartz copies both into the document info (without an intent it drops both, `markerNeedsOutputIntent`) — undocumented behavior, which `pdfxMarkerIsWritten` pins — and writes `Trapped` as the name `/False` that PDF/X requires. The info also carries `/Title`, `/CreationDate`, `/ModDate`, and the trailer an `/ID` — the rest of what PDF/X-3 asks of a file's metadata. `pdfinfo` then reports `PDF subtype: PDF/X-3:2002`, but only because it reads the marker.

So the structure of a PDF/X-3:2002 file is there; **compliance is not checked**. PDF/X-3:2002 forbids transparency, which Woodcase's renderer draws whenever a node has a translucent fill or an opacity below 1: a translucent fill stays in a marked file, an opacity below 1 silently unmarks it, and Woodcase has no validator and does not check the boxes either. Set ``PDFExporter/DocumentOptions/pdfxVersion`` only for pages known to avoid them, and preflight the file (Acrobat, or the printer's own checker) before claiming it to a printer. Without the marker, the boxes and output intent alone are an ordinary PDF a printer's preflight reads and converts.

## Topics

### Public API

- ``PenRenderer``
- ``SVGExporter``
- ``PDFExporter``

### A document's boards

- ``PenBoardRenderer``
- ``PenBoardSource``
- ``PenBoardSelection``
- ``PenBoardRenderOptions``
- ``PenNetworkAccess``
- ``PenBoardScene``
- ``ThemeCombination``

### More of the public API

- ``NodeOverrides``
- ``PenIconFontRegistry``
- ``PenFontRegistry``
- ``PenColorParser``
- ``PenHexColor``
- ``PenSVGPathParser``
- ``PenPath``
- ``PenPathCommand``
- ``PenPoint``
- ``PenBrowserPlaceholder``
- ``PenPostItExpansion``
- ``PenPostIt/DrawingOptions``
- ``ShaderFills``

### Connections

- ``PenNode/ConnectionData``
- ``PenNode/ConnectionData/Style``
- ``PenNode/ConnectionData/Routing``
- ``PenNode/ConnectionData/Arrowhead``
- ``PenNode/ConnectionData/Arrowhead/Shape``
- ``PenNode/ConnectionData/Route``
- ``PenNode/ConnectionData/Drawing``
- ``PenNode/connectionStyle``
- ``PenNode/connectionRoute(in:)``
- ``PenConnectorRoutes``
- ``PenConnectorRoutes/Line``
- ``PenConnectorRoutes/keepingLines(drawnIn:for:)``
- ``PenConnectorRoutes/settling(_:at:fonts:textMeasurer:)``
- ``PenNode/ConnectionData/Drawing/strokedOutline``
- ``PenNode/ConnectionData/Style/penOutlineStyle``
- ``PenNode/ConnectionData/Ends``
- ``PenNode/storedAsConnectorPath(along:keeping:)``
- ``PenDocument/storingConnectorsAsPaths(routes:)``
- ``PenNode/connectionDrawing(in:)``
- ``PenLayoutEngine/connectionEndpointRects(in:layoutRects:pageID:)``
- ``PenLayoutEngine/connectionBandContains(_:of:canvasRects:tolerance:)``
- ``PenLayoutEngine/connectionPaintedExtent(of:canvasRects:)``
- ``PenConnectionIndex``
