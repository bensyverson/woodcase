//
//  PDFReadBack.swift
//  WoodcaseTests
//

import CoreGraphics
import Foundation
import Testing

/// Reads a written PDF's raw objects back, so tests assert what the file holds rather
/// than what a reader infers from it.
enum PDFReadBack {
    /// Parses PDF bytes.
    static func document(_ data: Data) throws -> CGPDFDocument {
        let provider = try #require(CGDataProvider(data: data as CFData))
        return try #require(CGPDFDocument(provider))
    }

    /// A page box exactly as the page dictionary states it, in PDF space, or `nil` when
    /// the page has no such entry. `CGPDFPage.getBoxRect` falls back to the media box for
    /// a missing box, which would hide an absent one.
    static func box(_ key: String, ofPage number: Int, in document: CGPDFDocument) throws -> CGRect? {
        let page = try #require(document.page(at: number))
        let dictionary = try #require(page.dictionary)
        var array: CGPDFArrayRef?
        guard CGPDFDictionaryGetArray(dictionary, key, &array), let array else { return nil }
        var values: [CGFloat] = []
        for index in 0 ..< CGPDFArrayGetCount(array) {
            var value: CGPDFReal = 0
            #expect(CGPDFArrayGetNumber(array, index, &value))
            values.append(value)
        }
        try #require(values.count == 4)
        return CGRect(x: values[0], y: values[1], width: values[2] - values[0], height: values[3] - values[1])
    }

    /// The catalog's `/OutputIntents` array as dictionaries, empty when it has none.
    static func outputIntents(_ document: CGPDFDocument) throws -> [CGPDFDictionaryRef] {
        let catalog = try #require(document.catalog)
        var array: CGPDFArrayRef?
        guard CGPDFDictionaryGetArray(catalog, "OutputIntents", &array), let array else { return [] }
        return (0 ..< CGPDFArrayGetCount(array)).compactMap { index in
            var dictionary: CGPDFDictionaryRef?
            return CGPDFArrayGetDictionary(array, index, &dictionary) ? dictionary : nil
        }
    }

    /// A string entry of a dictionary.
    static func string(_ key: String, in dictionary: CGPDFDictionaryRef) -> String? {
        var value: CGPDFStringRef?
        guard CGPDFDictionaryGetString(dictionary, key, &value), let value else { return nil }
        return CGPDFStringCopyTextString(value) as String?
    }

    /// A name entry of a dictionary.
    static func name(_ key: String, in dictionary: CGPDFDictionaryRef) -> String? {
        var value: UnsafePointer<CChar>?
        guard CGPDFDictionaryGetName(dictionary, key, &value), let value else { return nil }
        return String(cString: value)
    }

    /// A stream entry's decoded bytes and its dictionary.
    static func stream(_ key: String, in dictionary: CGPDFDictionaryRef) -> (data: Data, dictionary: CGPDFDictionaryRef?)? {
        var stream: CGPDFStreamRef?
        guard CGPDFDictionaryGetStream(dictionary, key, &stream), let stream else { return nil }
        var format: CGPDFDataFormat = .raw
        guard let data = CGPDFStreamCopyData(stream, &format) else { return nil }
        return (data as Data, CGPDFStreamGetDictionary(stream))
    }

    /// An integer entry of a dictionary.
    static func integer(_ key: String, in dictionary: CGPDFDictionaryRef) -> Int? {
        var value: CGPDFInteger = 0
        return CGPDFDictionaryGetInteger(dictionary, key, &value) ? value : nil
    }
}
