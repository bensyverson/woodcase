//
//  PDFExporter+DocumentOptions.swift
//  Woodcase
//

import Foundation

public extension PDFExporter {
    /// What a PDF says about itself as a whole: its title, the printing condition it is
    /// prepared for, and the PDF/X marker.
    ///
    /// The defaults write none of it, which is the PDF the exporter has always written.
    ///
    /// **The marker is a claim the caller makes, not one the exporter checks.** Quartz
    /// writes a PDF 1.3 file, which is the base PDF/X-3:2002 requires, but it does not
    /// stop a page using what that standard forbids — transparency (any alpha below 1, a
    /// soft mask, a blend mode), which Woodcase's renderer draws freely — so set
    /// ``pdfxVersion`` only for pages known to avoid it, and preflight the file. Quartz
    /// writes the marker only beside an ``outputIntent``, and silently drops it from a
    /// file in which a page draws a transparency layer (a node's opacity below 1). See
    /// <doc:PenRendering#PDF-for-print>.
    struct DocumentOptions: Friendly {
        /// The PDF/X version a document claims in its info dictionary's `GTS_PDFXVersion`.
        public enum PDFXVersion: String, Friendly, CaseIterable {
            /// PDF/X-3:2002, ISO 15930-3: color-managed exchange on PDF 1.3.
            case x3_2002 = "PDF/X-3:2002"
        }

        /// Whether a document has been trapped, as its info dictionary's `/Trapped` says.
        /// PDF/X requires `true` or `false`; Woodcase never traps, so `false` is the
        /// honest value for its output.
        public enum Trapped: String, Friendly, CaseIterable {
            /// The document has been trapped.
            case `true` = "True"
            /// The document has not been trapped.
            case `false` = "False"
        }

        /// The document's title, or `nil` for none. PDF/X requires one.
        public var title: String?
        /// The printing condition the document is prepared for, or `nil` for none.
        public var outputIntent: OutputIntent?
        /// The PDF/X version to claim, or `nil` to claim none.
        public var pdfxVersion: PDFXVersion?
        /// Whether the document has been trapped, or `nil` to leave the key out. Quartz
        /// writes it under the same conditions as the marker.
        public var trapped: Trapped?

        /// Document options.
        ///
        /// - Parameters:
        ///   - title: The title, or `nil`.
        ///   - outputIntent: The printing condition, or `nil`.
        ///   - pdfxVersion: The PDF/X version to claim, or `nil`.
        ///   - trapped: The trapped state, or `nil`.
        public init(
            title: String? = nil,
            outputIntent: OutputIntent? = nil,
            pdfxVersion: PDFXVersion? = nil,
            trapped: Trapped? = nil
        ) {
            self.title = title
            self.outputIntent = outputIntent
            self.pdfxVersion = pdfxVersion
            self.trapped = trapped
        }
    }
}
