//
//  PenNode+TextGrowthSizes.swift
//  Woodcase
//

import Foundation

/// Which of a text's written sizes take effect.
///
/// Pen's schema says a text's `textGrowth` is "required before width/height take effect":
/// `auto` — or no growth at all — sets the text at its own size, one line per paragraph,
/// whatever `width` and `height` it writes; `fixed-width` wraps at the width and grows to
/// its lines, whatever `height` it writes; and `fixed-width-height` holds both (Ben's
/// ruling, 2026-12-05). Pen 0.3.22 lays an auto text with `width: 60` out 163 pt wide on
/// one line, one with `fill_container` past its column's edge, and a `fixed-width` text
/// 100 wide with `height: 10` out 51 tall (`layout-text-auto-ignores-size`).
///
/// An ignored size is ignored for the text's own box only. Pen still counts an ignored
/// `fill_container` as a fill in its parent's flex arithmetic: it takes a fill's share of
/// the main axis from its siblings and is left out of a `fit_content` parent's size
/// (``ignoredFills``, `layout-text-ignored-fill`).
public extension PenNode.TextData {
    /// One axis of a text's written size.
    enum SizeAxis: String, Friendly, CaseIterable {
        /// `width`.
        case width
        /// `height`.
        case height

        /// The axes a write names, width first: by raw key (`width`) or by property path
        /// (`kind.width`).
        ///
        /// - Parameter keys: The keys the write sets.
        /// - Returns: The axes among them.
        public static func written(by keys: some Sequence<String>) -> [SizeAxis] {
            let raw = Set(keys.map(NodePropertyCodec.rawKey(for:)))
            return allCases.filter { raw.contains($0.rawValue) }
        }
    }

    /// Whether the text wraps at its width: its growth is fixed, `fixed-width` or
    /// `fixed-width-height`. An `auto` text — written or absent — sets each paragraph on
    /// one line.
    var wrapsAtWidth: Bool {
        (textGrowth ?? .auto) != .auto
    }

    /// The width the text is laid out by: its written width, or `nil` — its content's — when
    /// its growth is `auto`.
    var laidOutWidth: PenSizing? {
        wrapsAtWidth ? width : nil
    }

    /// The height the text is laid out by: its written height under `fixed-width-height`,
    /// or `nil` — its lines' — under `auto` and `fixed-width`, which grow it to fit.
    var laidOutHeight: PenSizing? {
        textGrowth == .fixedWidthHeight ? height : nil
    }

    /// The axes on which the text writes a `fill_container` its growth ignores, width first.
    ///
    /// The text's own box keeps its content's size on them, but a flex parent still counts
    /// the fill: in a 400 row of a fill, such a text and a 50, Pen 0.3.22 gives the fill 175
    /// and draws the text 45 wide at x 175 (`PenLayoutEngine.flowWidthSizing(of:)`). So code
    /// generation writes the fill's share on the parent's main axis, as it does a sibling's.
    var ignoredFills: [SizeAxis] {
        ignoredSizes.filter { axis in
            if case .fillContainer? = axis == .width ? width : height {
                return true
            }
            return false
        }
    }

    /// The written sizes that do not take effect, width first: an `auto` text's width and
    /// height, and a `fixed-width` text's height, when they would size it otherwise. A
    /// bare `fit_content` is not one: it says what the growth does anyway.
    var ignoredSizes: [SizeAxis] {
        [(SizeAxis.width, width, laidOutWidth), (.height, height, laidOutHeight)].compactMap { axis, written, laidOut in
            switch written {
            case nil, .fitContent(fallback: nil)?: nil
            default: laidOut == nil ? axis : nil
            }
        }
    }
}
