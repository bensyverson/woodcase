//
//  PDFExporter+PageBoxes.swift
//  Woodcase
//

import CoreGraphics
import Foundation

public extension PDFExporter {
    /// The print boxes of one page, beside its media box.
    ///
    /// A printer reads the trim box as where the paper is cut and the bleed box as how far
    /// the artwork may run past it; the art box marks the meaningful content. Each is
    /// optional and written only when given.
    ///
    /// Rects are in the page's own coordinates with the origin at its **top left**, the
    /// space ``PDFExporter/Page/render`` draws in and the layout engine answers in, so a
    /// box can be read straight off a board's layout. The exporter flips them into PDF's
    /// bottom-left space as it writes them. PDF expects each box to lie within the media
    /// box and the trim box within the bleed box; the exporter writes what it is given.
    struct PageBoxes: Friendly {
        /// Where the finished page is cut, or `nil` for none.
        public var trimBox: CGRect?
        /// How far the artwork runs past the trim, or `nil` for none.
        public var bleedBox: CGRect?
        /// The extent of the page's meaningful content, or `nil` for none.
        public var artBox: CGRect?

        /// Print boxes for a page.
        ///
        /// - Parameters:
        ///   - trimBox: Where the page is cut, from its top left.
        ///   - bleedBox: How far the artwork runs, from its top left.
        ///   - artBox: The meaningful content, from its top left.
        public init(trimBox: CGRect? = nil, bleedBox: CGRect? = nil, artBox: CGRect? = nil) {
            self.trimBox = trimBox
            self.bleedBox = bleedBox
            self.artBox = artBox
        }
    }
}
