//
//  PDFExporter+OutputIntent.swift
//  Woodcase
//

import Foundation

public extension PDFExporter {
    /// The printing condition a PDF is prepared for: a PDF/X output intent (`/S /GTS_PDFX`)
    /// in the document catalog.
    ///
    /// It declares the condition; it converts nothing. The pages keep the color spaces
    /// they were drawn in, and the printer's RIP converts them to this condition.
    ///
    /// With ``DocumentOptions/PDFXVersion/x3_2002`` claimed as well, Quartz gives every
    /// page with neither a ``PageBoxes/trimBox`` nor a ``PageBoxes/artBox`` a trim box
    /// equal to its media box, since PDF/X requires one of them, until a page draws a
    /// transparency layer and Quartz drops the marker.
    struct OutputIntent: Friendly {
        /// The ICC profile of the printing condition, embedded as the intent's
        /// `/DestOutputProfile`; `nil` when ``outputConditionIdentifier`` names a
        /// condition in a registry and the reader is trusted to know it.
        public var iccProfile: Data?
        /// The condition's name, such as `CGATS21_CRPC1` or a printer's own.
        public var outputConditionIdentifier: String
        /// A human-readable name of the condition, or `nil`.
        public var outputCondition: String?
        /// The registry ``outputConditionIdentifier`` comes from, such as
        /// `http://www.color.org`, or `nil`.
        public var registryName: String?
        /// A description of the condition. PDF/X requires it when the identifier is not a
        /// registered name, which is whenever a profile is embedded for a custom condition.
        public var info: String?

        /// An output intent.
        ///
        /// - Parameters:
        ///   - iccProfile: The condition's ICC profile bytes, or `nil`.
        ///   - outputConditionIdentifier: The condition's name.
        ///   - outputCondition: A human-readable name, or `nil`.
        ///   - registryName: The registry the identifier comes from, or `nil`.
        ///   - info: A description of the condition, or `nil`.
        public init(
            iccProfile: Data?,
            outputConditionIdentifier: String,
            outputCondition: String? = nil,
            registryName: String? = nil,
            info: String? = nil
        ) {
            self.iccProfile = iccProfile
            self.outputConditionIdentifier = outputConditionIdentifier
            self.outputCondition = outputCondition
            self.registryName = registryName
            self.info = info
        }
    }
}
