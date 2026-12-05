//
//  LintCheck.swift
//  Woodcase
//

import Foundation

/// One thing ``DocumentLinter`` looks for.
///
/// The raw value is the check's stable id — what a finding prints, what `--json`
/// carries, and what a caller filters on. It never changes for a given check.
///
/// A check's ``severity`` is the severity its findings normally carry: an *error* is
/// something that cannot render as authored, a *warning* is something that renders
/// but almost certainly not as intended. ``pipeline`` is the one exception — a
/// finding mapped from a ``PenDiagnostic`` keeps the diagnostic's own severity.
public enum LintCheck: String, Friendly, CaseIterable {
    /// A diagnostic the processing pipeline produced, mapped into a finding.
    case pipeline

    /// A `ref` whose component is not defined in this document.
    case brokenRef = "broken-ref"

    /// An axis, or a value of one, that a variants set does not declare, written on a
    /// variant or asked for by a `ref`; or axis values written where there is no set.
    /// Pen drops it.
    case variantUndeclared = "variant-undeclared"

    /// A variant no choice of axis values draws, because earlier variants of its set
    /// match every one it would.
    case variantShadowed = "variant-shadowed"

    /// A `ref` to a variants set that no variant matches, so it draws the first — or
    /// nothing, for a set with no variants.
    case variantNoMatch = "variant-no-match"

    /// An `imports` entry whose library is not there to read: no file at the path, a
    /// library bundled with Pen (``PenLibraries/bundledScheme``), or a location that is not a file. Every
    /// instance through that alias draws nothing.
    case importNotFound = "import-not-found"

    /// An `imports` entry whose file is there but is not a .pen document this build
    /// reads. Every instance through that alias draws nothing.
    case importUnreadable = "import-unreadable"

    /// A library that itself imports another. Pen does not follow a library's own
    /// imports, so whatever in it reaches through that alias draws nothing.
    case importNotFollowed = "import-not-followed"

    /// A property that is still a `$variable` reference after variable resolution.
    case unresolvedVariable = "unresolved-variable"

    /// A text node that declares no fill, so it draws nothing, as Pen draws it.
    case textWithoutFill = "text-without-fill"

    /// A `fill_container` child of a `fit_content` parent on the same axis, which has
    /// nothing to fill.
    case fillContainerInFitParent = "fill-in-fit-parent"

    /// A `fit_content` container with no children, which has nothing to fit.
    case emptyFitContent = "empty-fit-content"

    /// A node whose settled rect falls outside its parent's.
    ///
    /// A clipping frame (`clip:true`) exempts overflow along the axis its
    /// `codegen.scroll` declares — a designed scroll, not a bug — and folds
    /// several children overflowing only its own stacking axis into one finding on
    /// the frame when nothing declares it. See <doc:WoodcaseLint>.
    case clipped

    /// An `icon` node whose `library` is not one this build knows.
    case unknownIconLibrary = "unknown-icon-library"

    /// An `icon` node whose `icon` name is not in its library's codepoint table.
    case unknownIcon = "unknown-icon"

    /// Two root nodes — artboards — whose settled rects sit on top of each other.
    case artboardOverlap = "artboard-overlap"

    /// Two children of one parent that share a name, so no name path tells them apart.
    case duplicateName = "duplicate-name"

    /// A text node whose box cannot grow and is shorter than its content needs, so
    /// the lines that fall outside it are not drawn at all.
    case textOverflow = "text-overflow"

    /// A text node whose settled width or height is zero while its content is
    /// non-empty, because its `textGrowth` holds that axis to `kind.width`/
    /// `kind.height` and the sizing has no fallback for the layout engine to use.
    case collapsedText = "collapsed-text"

    /// A text that writes a size its growth ignores: an `auto` text's — `textGrowth` absent
    /// or `auto` — `width` or `height`, which Pen sets at its own size, one line per
    /// paragraph, or a `fixed-width` text's `height`, which Pen grows to its lines
    /// (``PenNode/TextData/ignoredSizes``).
    case textSizeIgnored = "text-size-ignored"

    /// A `layout: "none"` frame with children whose width or height is `fit_content`
    /// with no fallback (or a fallback of 0). Pen settles an absolute frame's
    /// `fit_content` at its fallback, never around its children, so it is 0 on that
    /// axis: its fill is invisible, `clip` hides its children, and it takes no space in
    /// a flow.
    case collapsedAbsoluteFrame = "collapsed-absolute-frame"

    /// A ref's `descendants` entry carries a value the descendant it patches cannot
    /// decode, so expansion drops it and keeps the unpatched node.
    case overrideValueRejected = "override-value-rejected"

    /// A ref's `descendants` key names no descendant the component it instantiates
    /// defines, so the override never applies.
    case overrideTargetNotFound = "override-target-not-found"

    /// A ref's `descendants` entry carries a property keyed by a dotted path
    /// (`kind.content`) rather than the raw .pen name the merge reads, so it is
    /// silently absorbed and never applies.
    case overrideKeyUnread = "override-key-unread"

    /// A reusable node's `codegen.props` entry that `generate react` cannot
    /// turn into a prop: a value that is not a path, a path naming no descendant, or two
    /// entries reading the same field of one descendant.
    case codegenPropPath = "codegen-prop-path"

    /// A `codegen.role` value outside ``ComponentRole``, which
    /// `generate react` reads and drops.
    case codegenRole = "codegen-role"

    /// An instance whose descendant override no declared prop reads, on a definition
    /// that declares `codegen.props` at all — the emitter inlines the component rather than
    /// writing a tag for it.
    case codegenUnmappedOverride = "codegen-unmapped-override"

    /// A `mesh_gradient` paint Pen paints nothing for: its `colors`, or its `points` if
    /// any, do not number `columns × rows` (or `columns`, `rows` or `colors` is missing), the grid is under
    /// two vertices on an axis, or a point is malformed in a way Pen cannot place.
    case meshGradientDropped = "mesh-gradient-dropped"

    /// A `mesh_gradient` paint Pen paints, but not as authored: a color Pen's mesh reads
    /// as nothing (any length but 3, 6 or 8 hex digits, `#RGBA` included) or as another
    /// color (a digit that is not hex), a patch that folds over itself, or a malformed
    /// point Pen places its own way.
    case meshGradientDistorted = "mesh-gradient-distorted"

    /// A text node carrying a stroke, an underline or a strikethrough — keys Pen
    /// strips from text when it opens the file, and never draws.
    case textStyleStripped = "text-style-stripped"

    /// An enabled shader fill, in a node's fills or its stroke, or an enabled shader effect
    /// (format 2.21). Pen runs it; Woodcase runs no shader on any target, so a render, a
    /// shot or generated code leaves that paint out, or draws the node unprocessed.
    case shaderNotDrawn = "shader-not-drawn"

    /// A per-side stroke width on a shape without box sides — an ellipse, a polygon, a
    /// path or a line. Pen strokes it at the top width alone, all round, and draws no
    /// stroke when the top is missing; the other sides are never drawn.
    case perSideStrokeOnShape = "per-side-stroke-on-shape"

    /// A `note` with no width or height of its own — absent, or the 0×0 Pen saves an
    /// unsized note as — which lays out at ``PenPostIt/defaultSize`` on that axis. A
    /// notice: the note draws, at the default, and writing the size only makes it
    /// explicit.
    case noteUnsized = "note-unsized"

    /// A node whose metadata keeps Woodcase keys under their spelling from before
    /// `metadata.woodcase` — `_props`, `_role`, a post-it's bare `state` — which are
    /// still read. A notice: nothing is wrong, and `woodcase migrate` moves them in.
    case metadataOldStyle = "metadata-old-style"

    /// A plain note — not a comment — that still carries a `state`. Only
    /// comments are open or resolved (Ben's ruling, 2026-10-11), so a note's state draws
    /// nothing. A notice: the value is the author's, so it is named rather than dropped,
    /// as a legacy `kind` is left as written.
    case noteState = "note-state"

    /// A text node whose `metadata.woodcase.spans` were made for other content than its
    /// own — its words were changed by a tool that does not know about runs, such as Pen —
    /// so its styling is ignored and it draws plain (``PenNode/hasStaleTextSpans``).
    case spansStale = "spans-stale"

    /// A node whose `metadata.woodcase.strokeDash` every target draws solid: one no target
    /// can draw (``PenStrokeDash/problem(in:)``).
    case strokeDashIgnored = "stroke-dash-ignored"

    /// A connection whose `metadata.woodcase` routing or arrowhead is not a spelling Woodcase
    /// draws, so it draws straight or bare instead (``PenNode/connectionStyle``).
    case connectionStyleIgnored = "connection-style-ignored"

    /// A `connection` whose ends are not both on its own page, so it joins nothing and
    /// draws nothing.
    case connectionAcrossPages = "connection-across-pages"

    /// A `connection` whose source or target names no node, so it joins nothing: Woodcase
    /// draws nothing for it and cannot route the path a file stores it as.
    case connectionEndMissing = "connection-end-missing"

    /// A node whose `metadata.woodcase.shadowSpread` holds an entry made for a shadow the
    /// node no longer has at that place, so the shadow casts without its spread
    /// (``PenNode/hasStaleShadowSpread``).
    case shadowSpreadStale = "shadow-spread-stale"

    /// A node whose lowest drawn paint has a blend mode. A paint blends only within its
    /// node's paint stack (`PenPaintStack`), so the lowest blends with nothing and draws
    /// as normal, where Pen blends it with what lies behind the node. The fix moves the blend
    /// to the node, which restores the Pen-style look.
    case paintBlendLowest = "paint-blend-lowest"

    /// An instance that overrides a Woodcase-owned key — in a `descendants` override's
    /// `metadata.woodcase`, or in its own `ref` node's, its lock among them — which Pen drops
    /// when it saves the file. One notice per instance, listing the keys at their natural
    /// paths: the instance draws as written here, and nothing needs fixing.
    case penDropsOverride = "pen-drops-override"

    /// Components that contain each other — a component that renders an instance of
    /// itself, directly or through others (``ComponentLoop``). One finding per loop, at
    /// the top of the report.
    case componentLoop = "component-loop"

    /// A page holding keys beyond `id`, `name` and `children`, `metadata` among them,
    /// which Pen strips when it saves the file.
    case pageKeyStripped = "page-key-stripped"

    /// A page with no name, or a blank one, which Pen renames `Page N` when it saves the
    /// file.
    case pageNameBlank = "page-name-blank"

    /// The severity findings of this check carry.
    ///
    /// ``pipeline`` findings override it with the diagnostic's own severity; every
    /// other check's findings use this. ``unknownIcon`` and ``unknownIconLibrary`` are
    /// errors rather than warnings for the same reason ``brokenRef`` is: the node
    /// draws nothing at all, exactly like an instance of a missing component — not a
    /// rendered result that merely looks wrong. ``duplicateName`` is a warning for the
    /// opposite reason: both nodes render exactly as authored, and only a later
    /// address lookup is at risk. ``textOverflow`` is a warning rather than an error
    /// because the node does draw — the lines that fit are painted, and only the ones
    /// past the fold are lost. ``overrideValueRejected``, ``overrideTargetNotFound``
    /// and ``overrideKeyUnread`` are errors for the same reason as the write-time
    /// refusal they mirror: the override is silently dropped, so the instance draws
    /// the component's unpatched default instead of what the file says it should.
    /// ``importNotFound`` and ``importUnreadable`` are errors on ``brokenRef``'s reading:
    /// every instance through the alias draws nothing. ``importNotFollowed`` is a
    /// warning, because it costs something only where the library reaches through its
    /// own import — which the library's author may never do.
    /// ``codegenPropPath`` and ``codegenRole`` are errors on that same reading — a
    /// declaration the file makes that `generate react` reads and discards — while
    /// ``codegenUnmappedOverride`` is a warning, because the emitter does produce the
    /// right pixels for it: it inlines the component rather than dropping anything.
    /// ``collapsedText`` and ``collapsedAbsoluteFrame`` are warnings for the same reason
    /// ``fillContainerInFitParent`` and ``emptyFitContent`` are: the node still draws, at
    /// whatever the collapsed axis leaves it, rather than being dropped outright.
    /// ``textSizeIgnored`` is a warning because the text draws as Pen draws it; only a
    /// value in the file reads as if it did something.
    /// ``meshGradientDropped`` is an error because Pen paints nothing for the fill, and
    /// removes it outright on load when its counts are wrong; ``meshGradientDistorted`` and ``textStyleStripped``
    /// are warnings because Pen still draws the node, only not as the file says.
    /// ``shaderNotDrawn`` is a warning on the same reading from the other side: the file
    /// is well formed and Pen draws it as written; only Woodcase's render and code differ.
    /// So is ``paintBlendLowest``: the file is well formed, and only Pen draws it otherwise.
    /// ``pageNameBlank`` is a warning because a save through Pen renames the page. ``perSideStrokeOnShape`` is a warning because the node draws, Pen and Woodcase alike,
    /// only not with the widths the file writes. ``spansStale`` is a warning on the same
    /// reading: the text draws, but plain, not as its styling says. ``noteUnsized`` is a notice: nothing is
    /// wrong with the note, which draws at the post-it default; ``metadataOldStyle`` is one
    /// too, since old spellings are still read, and so is ``noteState``, since a note's state
    /// only draws nothing, and ``penDropsOverride``, since the instance draws as written and
    /// only a save through Pen loses its overrides. ``componentLoop`` is an
    /// error: an edit refuses to make one, and the nesting it closes draws nothing. So is
    /// ``connectionAcrossPages``: the connector draws nothing.
    public var severity: PenDiagnostic.Severity {
        switch self {
        case .noteUnsized, .metadataOldStyle, .noteState, .penDropsOverride:
            .notice
        case .pipeline, .textWithoutFill, .fillContainerInFitParent, .emptyFitContent, .clipped,
             .artboardOverlap, .duplicateName, .textOverflow, .codegenUnmappedOverride, .collapsedText, .textSizeIgnored,
             .collapsedAbsoluteFrame, .meshGradientDistorted, .textStyleStripped, .importNotFollowed,
             .shaderNotDrawn, .perSideStrokeOnShape, .spansStale, .strokeDashIgnored, .connectionStyleIgnored,
             .connectionEndMissing, .shadowSpreadStale, .paintBlendLowest, .pageKeyStripped,
             .pageNameBlank, .variantUndeclared, .variantShadowed, .variantNoMatch:
            .warning
        case .brokenRef, .importNotFound, .importUnreadable, .unresolvedVariable, .unknownIcon, .unknownIconLibrary,
             .overrideValueRejected, .overrideTargetNotFound, .overrideKeyUnread,
             .codegenPropPath, .codegenRole, .meshGradientDropped, .componentLoop, .connectionAcrossPages:
            .error
        }
    }

    /// One line saying what the check looks for, for a help listing.
    public var summary: String {
        switch self {
        case .pipeline:
            "A diagnostic from the parse, migration, font or render pipeline."
        case .brokenRef:
            "A component instance whose component this document does not define."
        case .variantUndeclared:
            "A variant, or a ref, naming an axis or value its variants set does not declare, which Pen drops."
        case .variantShadowed:
            "A variant no axis choice draws, because earlier variants of its set match every one."
        case .variantNoMatch:
            "A ref to a variants set no variant matches, which draws the first variant, or nothing."
        case .importNotFound:
            "An import whose library is not there to read, so its instances draw nothing."
        case .importUnreadable:
            "An import whose file is not a readable .pen document, so its instances draw nothing."
        case .importNotFollowed:
            "A library that imports another, which Pen does not follow."
        case .unresolvedVariable:
            "A property still holding a $variable reference after resolution."
        case .textWithoutFill:
            "A text node with no fill, which draws nothing, as Pen draws it."
        case .fillContainerInFitParent:
            "A fill_container node inside a fit_content parent on the same axis."
        case .emptyFitContent:
            "A fit_content container with no children to size itself from."
        case .clipped:
            "A node's settled rect falls outside its parent's, along an axis no scroll annotation declares."
        case .unknownIconLibrary:
            "An icon node whose library this build does not bundle or know about."
        case .unknownIcon:
            "An icon node whose name is not in its library's codepoint table."
        case .artboardOverlap:
            "Two root nodes whose settled rects sit on top of each other."
        case .duplicateName:
            "Two children of one parent share a name, so no name path tells them apart."
        case .textOverflow:
            "A text node's box cannot grow and is too short for its content, so lines are not drawn."
        case .collapsedText:
            "A text node's settled width or height is zero while its content is non-empty."
        case .textSizeIgnored:
            "A text's written width or height its textGrowth ignores: an auto text's size, or a fixed-width text's height."
        case .collapsedAbsoluteFrame:
            "A layout:none frame with children and no width or height, which settles at 0 on that axis, as Pen settles it."
        case .overrideValueRejected:
            "A ref's stored override carries a value the descendant it patches cannot decode."
        case .overrideTargetNotFound:
            "A ref's stored override key names no descendant Pen lets it reach, so Pen drops it."
        case .overrideKeyUnread:
            "A ref's stored override carries a property path instead of the raw .pen key the merge reads."
        case .codegenPropPath:
            "A component's codegen.props entry is not a path, names no descendant, or reads a field another entry already reads."
        case .codegenRole:
            "A component's codegen.role is not one generate react knows, so the role is read and dropped."
        case .codegenUnmappedOverride:
            "An instance overrides a descendant no declared prop reads, so codegen inlines the component."
        case .meshGradientDropped:
            "A mesh gradient whose colors or points do not fill its grid, whose grid is under 2×2, or with a point Pen cannot read: Pen paints nothing."
        case .meshGradientDistorted:
            "A mesh gradient with a color Pen misreads (such as #RGBA), a patch that folds over itself, or a malformed point Pen repairs: Pen paints it wrong."
        case .textStyleStripped:
            "A text node with a stroke, underline or strikethrough, which Pen strips on load and never draws."
        case .shaderNotDrawn:
            "A shader fill or effect, which Pen runs and Woodcase does not draw on any target."
        case .perSideStrokeOnShape:
            "A per-side stroke width on an ellipse, polygon, path or line, which Pen draws at the top width alone."
        case .noteUnsized:
            "A note with no width or height of its own, which lays out at the 200×200 post-it default."
        case .metadataOldStyle:
            "Woodcase metadata kept under its old spelling (_props, a post-it's bare state); still read, and woodcase migrate moves it in."
        case .noteState:
            "A plain note that carries a state, which only a comment has; it is not drawn."
        case .spansStale:
            "A text whose styled runs were made for other words than its content, so it draws plain."
        case .strokeDashIgnored:
            "A stroke dash every target draws solid: on per-side widths, or one no target can draw."
        case .connectionStyleIgnored:
            "A connection routing or arrowhead Woodcase does not know, so it draws straight or bare."
        case .shadowSpreadStale:
            "A shadow spread made for a shadow the node no longer has there, so it casts without it."
        case .paintBlendLowest:
            "A blended paint lowest in its node's stack, which blends with nothing here but with what lies behind the node in Pen."
        case .connectionAcrossPages:
            "A connection whose ends are not both on its page, so it draws nothing."
        case .connectionEndMissing:
            "A connection whose source or target names no node, so it draws nothing."
        case .pageKeyStripped:
            "A page holding keys beyond id, name and children, which Pen strips when it saves the file."
        case .pageNameBlank:
            "A page with no name, or a blank one, which Pen renames when it saves the file."
        case .penDropsOverride:
            "An instance overriding a Woodcase-owned key (a dash, a lock, a blend), which Pen drops when it saves the file."
        case .componentLoop:
            "Components that contain each other, directly or through others; that nesting is not drawn."
        }
    }
}
