//
//  PenPostIt+Style.swift
//  Woodcase
//

import Foundation

public extension PenPostIt {
    /// The rev 2 look's numbers: every color, radius and size a note is drawn with.
    ///
    /// Penumbra's notes design (`../Penumbra/project/2026-10-11-notes-comments-and-spans.md`,
    /// decision 12) and its mockup set them; ``standard`` is that look. The expansion
    /// (``PenPostIt/expansion(of:width:height:style:measure:identityColor:body:)``) reads
    /// them, so a renderer never does: it draws the parts it is given. See
    /// <doc:PenPostItLook>.
    ///
    /// Geometry is in points at a look scale of 1 (``PenNode/noteScale``). The paper's
    /// radius, hairline and shadows, the padding and the author line are multiplied by the node's look scale, independent of its type size (Ben's ruling of
    /// 2026-10-20); the marks set in the body's lines — a bullet, a checkbox's edge and
    /// corner, a check mark — by its type size over ``PenPostIt/defaultFontSize``, since
    /// they follow its letters.
    struct Style: Friendly {
        /// The rev 2 look.
        public static let standard = Style()

        /// Creates the rev 2 look; change a property to vary it.
        public init() {}

        // MARK: Paper

        /// A note's corner radius.
        public var noteCornerRadius: Double = 6
        /// The hairline inside a note's edge: 6% black.
        public var hairline = PenHexColor(red: 0, green: 0, blue: 0, alpha: 0x0F)
        /// The hairline's width.
        public var hairlineWidth: Double = 1
        /// The soft shadows a note casts, nearest first.
        public var shadows: [PenPostItExpansion.Shadow] = [
            PenPostItExpansion.Shadow(
                offsetX: 0, offsetY: 1, blur: 3, color: PenHexColor(red: 0, green: 0, blue: 0, alpha: 0x1A)
            ),
            PenPostItExpansion.Shadow(
                offsetX: 0, offsetY: 4, blur: 12, color: PenHexColor(red: 0, green: 0, blue: 0, alpha: 0x14)
            ),
        ]

        // MARK: Ink

        /// The ink on paper brighter than ``darkPaperLuminance``: black at 86%, 55% and 38%.
        public var inkOnLight = Ink(
            primary: PenHexColor(red: 0, green: 0, blue: 0, alpha: 219),
            secondary: PenHexColor(red: 0, green: 0, blue: 0, alpha: 140),
            tertiary: PenHexColor(red: 0, green: 0, blue: 0, alpha: 97)
        )
        /// The ink on darker paper: white at 92%, 55% and 38%.
        public var inkOnDark = Ink(
            primary: PenHexColor(red: 255, green: 255, blue: 255, alpha: 235),
            secondary: PenHexColor(red: 255, green: 255, blue: 255, alpha: 140),
            tertiary: PenHexColor(red: 255, green: 255, blue: 255, alpha: 97)
        )
        /// The relative luminance at or below which paper takes ``inkOnDark``.
        public var darkPaperLuminance: Double = 0.36

        // MARK: Labels and the author line

        /// The family every chrome label is set in, whatever the body's.
        public var labelFontFamily: String = PenTextStyle.defaultFontFamily
        /// The author line's size.
        public var labelFontSize: Double = 11
        /// The labels' line height, as a multiple of their size.
        public var labelLineHeight: Double = 1.35
        /// The author name's weight.
        public var authorWeight: Double = 500
        /// The space between the body and the author line.
        public var footerGap: Double = 8
        /// The identity dot's diameter.
        public var identityDotDiameter: Double = 8
        /// The space between the identity dot and the name.
        public var identityDotGap: Double = 5
        /// The light ring an identity dot takes on paper that takes ``inkOnDark``, so a
        /// dark hue still reads: white at 80%.
        public var identityRingOnDark = PenHexColor(red: 0xFF, green: 0xFF, blue: 0xFF, alpha: 0xCC)
        /// The ring's width, inside the dot's edge.
        public var identityRingWidth: Double = 1

        // MARK: Body marks

        /// A list bullet's diameter: a dot that reads at 13 points, drawn in the body ink.
        public var bulletDiameter: Double = 5
        /// A checkbox's side, as a multiple of the body's cap height. The box is centered on
        /// the capitals' midline, so it lines up with the text at any size (Ben, 2026-10-11:
        /// a cap-height box read small).
        public var checkboxScale: Double = 1.17
        /// A checkbox's corner radius.
        public var checkboxCornerRadius: Double = 2.5
        /// The edge of an open checkbox.
        public var checkboxStroke: Double = 1.25
        /// The stroke of a done checkbox's check mark.
        public var checkMarkStroke: Double = 1.6
    }
}
