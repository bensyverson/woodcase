//
//  PDFExporter+Quartz.swift
//  Woodcase
//

import CoreGraphics
import Foundation

/// The dictionaries a Quartz PDF context reads its document and page options from.
extension PDFExporter {
    /// The context's auxiliary dictionary for a document's options.
    ///
    /// `GTS_PDFXVersion` and `Trapped` have no `kCGPDFContext` constant; Quartz copies
    /// them from this dictionary into the document info, writing `Trapped` as a name, but
    /// only beside an output intent and only while no page draws a transparency layer.
    ///
    /// - Throws: ``ExportError/invalidICCProfile`` when the intent's profile cannot be read.
    static func auxiliaryInfo(_ options: DocumentOptions) throws -> [CFString: Any] {
        var info: [CFString: Any] = [:]
        if let title = options.title {
            info[kCGPDFContextTitle] = title
        }
        if let intent = options.outputIntent {
            info[kCGPDFContextOutputIntent] = try outputIntentDictionary(intent)
        }
        if let version = options.pdfxVersion {
            info["GTS_PDFXVersion" as CFString] = version.rawValue
        }
        if let trapped = options.trapped {
            info["Trapped" as CFString] = trapped.rawValue
        }
        return info
    }

    private static func outputIntentDictionary(_ intent: OutputIntent) throws -> [CFString: Any] {
        var dictionary: [CFString: Any] = [
            kCGPDFXOutputIntentSubtype: "GTS_PDFX",
            kCGPDFXOutputConditionIdentifier: intent.outputConditionIdentifier,
        ]
        dictionary[kCGPDFXOutputCondition] = intent.outputCondition
        dictionary[kCGPDFXRegistryName] = intent.registryName
        dictionary[kCGPDFXInfo] = intent.info
        if let profile = intent.iccProfile {
            // Quartz takes the profile as a color space and embeds its ICC data.
            guard let space = CGColorSpace(iccData: profile as CFData) else {
                throw ExportError.invalidICCProfile
            }
            dictionary[kCGPDFXDestinationOutputProfile] = space
        }
        return dictionary
    }

    /// The `beginPDFPage` dictionary for a page: its media box and whichever print boxes
    /// it has, flipped from the page's top left into PDF space.
    ///
    /// Each box goes in as the raw bytes of a `CGRect`, the form Quartz reads; a bridged
    /// `CGRect` value is silently ignored.
    static func pageInfo(_ page: Page) -> [CFString: Any] {
        func flipped(_ rect: CGRect) -> CGRect {
            CGRect(x: rect.minX, y: page.height - rect.maxY, width: rect.width, height: rect.height)
        }
        func encoded(_ rect: CGRect) -> CFData {
            withUnsafeBytes(of: rect) { Data($0) } as CFData
        }
        var info: [CFString: Any] = [
            kCGPDFContextMediaBox: encoded(CGRect(x: 0, y: 0, width: page.width, height: page.height)),
        ]
        info[kCGPDFContextTrimBox] = page.boxes.trimBox.map { encoded(flipped($0)) }
        info[kCGPDFContextBleedBox] = page.boxes.bleedBox.map { encoded(flipped($0)) }
        info[kCGPDFContextArtBox] = page.boxes.artBox.map { encoded(flipped($0)) }
        return info
    }
}
