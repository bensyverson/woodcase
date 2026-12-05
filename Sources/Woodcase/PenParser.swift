//
//  PenParser.swift
//  Woodcase
//
//  Created by Claude on 2026-03-22.
//

import Foundation

/// Stateless parser for the .pen scene graph format.
///
/// `PenParser` decodes and encodes ``PenDocument`` values, dispatching on the
/// document's declared `version` on the way in:
///
/// | Declared version | Handling |
/// | --- | --- |
/// | 2.8 – 2.10 | ``PenLegacyMigrator`` rewrites the JSON tree, then the current decoder runs |
/// | below 2.8 | migrated as legacy, with a warning |
/// | 2.11 – 2.25 | the rules ``PenLegacyMigrator/rules(upgrading:)`` picks rewrite the tree, then the current decoder; a warning for a version never observed in the wild |
/// | 2.26 | current decoder |
/// | newer 2.x | read-only: current decoder, with a notice; the declared version is kept |
/// | any other major | read-only if it passes the structural probe, with a warning; otherwise ``PenParserError/differentMajor(url:version:reason:)`` |
/// | unparsable | ``PenParserError/unsupportedVersion(url:version:)`` |
/// | absent | migrated as legacy, with a warning |
///
/// A document older than the model reports ``PenDocument/currentFormatVersion``; one
/// newer or of another major reports the version it declared, so no writer mistakes it
/// for a file it may rewrite. There is one in-memory model either way. See <doc:PenEngine>.
///
/// ```swift
/// let diagnostics = PenDiagnosticCollector()
/// let document = try PenParser.parse(jsonData, diagnostics: diagnostics)
/// let roundTripped = try PenParser.encode(document)
/// ```
public enum PenParser {
    // MARK: - Parsing

    /// Parses raw JSON data into a ``PenDocument``.
    ///
    /// - Parameters:
    ///   - data: UTF-8 encoded JSON data in the .pen format.
    ///   - diagnostics: Optional collector notified about version handling and
    ///     any data a legacy migration discards.
    /// - Returns: A fully decoded ``PenDocument``, reporting ``PenDocument/currentFormatVersion``
    ///   unless it declared a newer or a different major version.
    /// - Throws: ``PenParserError/unsupportedVersion(url:version:)`` if the declared version is
    ///   unreadable, ``PenParserError/differentMajor(url:version:reason:)`` if it is another major
    ///   that fails the structural probe, or ``PenParserError/decodingFailed(url:underlying:)`` if the JSON is invalid or
    ///   does not conform to the expected .pen structure. Neither names a file: these
    ///   are bytes, and ``PenParserError/url`` is `nil`.
    public static func parse(_ data: Data, diagnostics: PenDiagnosticCollector? = nil) throws -> PenDocument {
        try parse(data, from: nil, diagnostics: diagnostics)
    }

    /// Parses raw JSON data known to have come from a particular file.
    ///
    /// This is the one entry point that fills ``PenParserError/url`` in, so that a
    /// caller holding the bytes rather than the path — ``PenFileTransaction``, which
    /// reads them under its lock — still fails with an error naming the file.
    ///
    /// - Parameters:
    ///   - data: UTF-8 encoded JSON data in the .pen format.
    ///   - url: The file the bytes were read from, or `nil` if they came from memory.
    ///   - diagnostics: Optional collector notified about version handling and
    ///     any data a legacy migration discards.
    /// - Returns: A fully decoded ``PenDocument``.
    /// - Throws: ``PenParserError``, naming `url`.
    static func parse(
        _ data: Data,
        from url: URL?,
        diagnostics: PenDiagnosticCollector? = nil
    ) throws -> PenDocument {
        do {
            let probe: VersionProbe
            do {
                probe = try JSONDecoder().decode(VersionProbe.self, from: data)
            } catch {
                throw PenParserError.decodingFailed(url: nil, underlying: error)
            }

            switch try route(declaredVersion: probe.version, diagnostics: diagnostics) {
            case let .decodeAsIs(relation):
                var document = try decode(data, reportingLooseNodes: diagnostics).protectingTextDecoration()
                // Upgrading an older minor is what the model's output is; downgrading a
                // newer one is how a newer Pen's data gets migrated away behind our back.
                if relation != .newerMinor {
                    document.version = PenDocument.currentFormatVersion
                    document = upgraded(document, diagnostics: diagnostics)
                }
                return document
            case let .migrate(version):
                var document: PenDocument
                // An older file has no pages, so only a current one is at fault for that.
                let report = version == .current ? diagnostics : nil
                let rules = PenLegacyMigrator.rules(upgrading: version)
                if !rules.contains(where: { $0.mayApply(to: data) }) {
                    // Nothing in these bytes for any rule to rewrite: skip the tree round
                    // trip, which would cost a second full decode.
                    document = try decode(data, reportingLooseNodes: report)
                } else {
                    let migrated = try PenLegacyMigrator.migrate(tree(from: data), rules: rules, diagnostics: diagnostics)
                    document = try decode(reencode(migrated), reportingLooseNodes: report)
                }
                document = document.protectingTextDecoration()
                document.version = PenDocument.currentFormatVersion
                return upgraded(document, diagnostics: diagnostics)
            case let .probeDifferentMajor(version):
                let document = try StructuralProbe.decode(data, declaring: version)
                warnReadOnly(version, diagnostics: diagnostics)
                return document
            }
        } catch let error as PenParserError {
            throw error.attaching(url)
        }
    }

    /// Parses a JSON string into a ``PenDocument``.
    ///
    /// - Parameters:
    ///   - string: A JSON string in the .pen format.
    ///   - diagnostics: Optional collector notified about version handling and
    ///     any data a legacy migration discards.
    /// - Returns: A fully decoded ``PenDocument``.
    /// - Throws: ``PenParserError/invalidString`` if the string cannot be converted to UTF-8,
    ///   or the errors thrown when decoding the data.
    public static func parse(_ string: String, diagnostics: PenDiagnosticCollector? = nil) throws -> PenDocument {
        guard let data = string.data(using: .utf8) else {
            throw PenParserError.invalidString
        }
        return try parse(data, diagnostics: diagnostics)
    }

    /// Parses a .pen file at the given URL into a ``PenDocument``.
    ///
    /// - Parameters:
    ///   - url: A file URL pointing to a .pen JSON file, or to a `.umbra` bundle, whose
    ///     `document.pen` is read (``PenLocation``).
    ///   - diagnostics: Optional collector notified about version handling and
    ///     any data a legacy migration discards.
    /// - Returns: A fully decoded ``PenDocument``.
    /// - Throws: ``PenParserError/fileReadFailed(url:underlying:)`` if the file cannot be read,
    ///   or the errors thrown when decoding the data — every one of them naming `url`.
    public static func parse(contentsOf url: URL, diagnostics: PenDiagnosticCollector? = nil) throws -> PenDocument {
        // A bundle is read through its document.pen; see PenLocation.
        let url = PenLocation(url).document
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw PenParserError.fileReadFailed(url: url, underlying: error)
        }
        return try parse(data, from: url, diagnostics: diagnostics)
    }

    // MARK: - Decoding

    /// The passes a document this build may write goes through after decoding: the
    /// repair of its pages and ids, and the move of a note's tint into its color.
    private static func upgraded(_ document: PenDocument, diagnostics: PenDiagnosticCollector?) -> PenDocument {
        document
            .repairingStructure(diagnostics: diagnostics)
            .adoptingNativeNoteColor(diagnostics: diagnostics)
    }

    private static func decode(
        _ data: Data, reportingLooseNodes report: PenDiagnosticCollector?
    ) throws -> PenDocument {
        let decoder = JSONDecoder()
        decoder.userInfo[.penLooseNodeReport] = report
        do {
            return try decoder.decode(PenDocument.self, from: data)
        } catch {
            throw PenParserError.decodingFailed(url: nil, underlying: error)
        }
    }

    private static func tree(from data: Data) throws -> [String: AnyCodable] {
        do {
            return try JSONDecoder().decode([String: AnyCodable].self, from: data)
        } catch {
            throw PenParserError.decodingFailed(url: nil, underlying: error)
        }
    }

    private static func reencode(_ tree: [String: AnyCodable]) throws -> Data {
        do {
            return try JSONEncoder().encode(tree)
        } catch {
            throw PenParserError.decodingFailed(url: nil, underlying: error)
        }
    }

    // MARK: - Encoding

    /// Encodes a ``PenDocument`` to JSON data.
    ///
    /// This is for comparing and passing documents around, and checks no version: never
    /// write its output over a .pen file. ``encodeForFile(_:connectorRoutes:)`` makes a file's bytes.
    ///
    /// Every text's underline and strikethrough are written protected from Pen
    /// (``PenDocument/protectingTextDecoration()``), as every parse reads them, and every
    /// dash in format 2.26's own `strokeDash` (``PenDocument/spellingStrokeDashes()``).
    ///
    /// - Parameter document: The document to encode.
    /// - Returns: UTF-8 encoded JSON data.
    public static func encode(_ document: PenDocument) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(document.protectingTextDecoration().spellingStrokeDashes())
    }

    /// Encodes a ``PenDocument`` to a JSON string.
    ///
    /// - Parameter document: The document to encode.
    /// - Returns: A JSON string representation.
    public static func encodeToString(_ document: PenDocument) throws -> String {
        let data = try encode(document)
        return String(decoding: data, as: UTF8.self)
    }

    /// Encodes the bytes of a .pen file: ``encodeCanonical(_:connectorRoutes:)``, refused for
    /// a document this build may only read.
    ///
    /// Every writer of a file goes through here — ``PenFileTransaction``,
    /// ``PenFileMigrator``, and an app that writes the bytes itself, such as an
    /// `NSDocument` making a copy.
    ///
    /// Every connection is written as the `path` Pen keeps
    /// (``PenDocument/storingConnectorsAsPaths(routes:)``), drawn along `connectorRoutes`.
    /// A writer that has laid the document out passes the routes from its layout; with
    /// none, the document is laid out here to find them
    /// (``PenConnectorRoutes/settling(_:textMeasurer:)-(PenDocument,_)``), and only when it
    /// has a connection.
    ///
    /// - Parameters:
    ///   - value: The document to write. A value that is not a ``PenDocument`` declares no
    ///     version, and is encoded as it is.
    ///   - connectorRoutes: Each connection's route on its page's canvas, or `nil` to
    ///     route them here.
    /// - Returns: UTF-8 encoded JSON data, ending in a newline.
    /// - Throws: ``PenFormatWriteRefusal``, naming no file, for a ``PenDocument`` of a
    ///   newer minor or another major version; what ``encodeCanonical(_:connectorRoutes:)`` throws.
    public static func encodeForFile(
        _ value: some Encodable, connectorRoutes: PenConnectorRoutes? = nil
    ) throws -> Data {
        try (value as? PenDocument)?.requireWritableFormat(at: nil)
        return try encodeCanonical(value, connectorRoutes: connectorRoutes)
    }

    /// Encodes a value the way a .pen file is laid out on disk: sorted keys, two-space
    /// indentation, unescaped slashes in URLs, and a trailing newline.
    ///
    /// ``encode(_:)`` stays compact — it is what round-trip comparisons and the
    /// editing layer want. This form reads and diffs like a hand-written file.
    ///
    /// A fragment of a document — a single ``PenNode`` printed by `woodcase get`, say —
    /// comes out in the same layout, but as Woodcase holds it: a dash stays in
    /// `metadata.woodcase.strokeDash`, which every parse reads, since only a whole
    /// ``PenDocument`` is spelled as a file writes it. A document of any version is encoded,
    /// which is why this is for printing: to write a file, use ``encodeForFile(_:connectorRoutes:)``,
    /// which checks the version.
    ///
    /// A whole document's connections are written as the paths Pen keeps
    /// (``PenDocument/storingConnectorsAsPaths(routes:)``), as
    /// ``encodeForFile(_:connectorRoutes:)`` says; a fragment's stay `connection` nodes, as
    /// Woodcase holds them.
    ///
    /// - Parameters:
    ///   - value: The document, or the fragment of one, to encode.
    ///   - connectorRoutes: A document's connection routes, or `nil` to lay it out and
    ///     route them here when it has a connection.
    /// - Returns: UTF-8 encoded JSON data, ending in a newline.
    /// - Throws: ``PenNestingRefusal`` for a tree nested too deeply to write; otherwise
    ///   whatever `JSONEncoder` throws.
    public static func encodeCanonical(
        _ value: some Encodable, connectorRoutes: PenConnectorRoutes? = nil
    ) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]
        // A whole document's text decoration is protected from Pen on the way out, as
        // `encode(_:)` protects it (``PenDocument/protectingTextDecoration()``).
        // Its connections are stored as paths, and then every dash, a connector path's a
        // Pen user gave it included, is spelled in the format's own key
        // (``PenDocument/spellingStrokeDashes()``).
        let protected: any Encodable = try (value as? PenDocument).map { document in
            let routes = document.hasConnection ? connectorRoutes ?? PenConnectorRoutes.settling(document) : PenConnectorRoutes()
            return try document.storingConnectorsAsPaths(routes: routes).protectingTextDecoration().spellingStrokeDashes()
        } ?? value
        do {
            let pretty = try String(decoding: encoder.encode(protected), as: UTF8.self)
            return Data((tightenKeySeparators(in: pretty) + "\n").utf8)
        } catch let error as EncodingError where PenNestingRefusal.explains(error) {
            throw PenNestingRefusal()
        }
    }

    /// Rewrites Foundation's `"key" : value` pretty-printing as the conventional
    /// `"key": value`.
    ///
    /// A line is rewritten when it opens, after its indentation, with a string followed
    /// by ` : ` — which, in pretty-printed JSON, only a key can: JSON escapes newlines
    /// inside strings, so a *value* containing `" : "` is always preceded on its line by
    /// its own key and never matches. The string ends at its first quote not escaped by a
    /// backslash.
    ///
    /// It scans bytes rather than matching a `Regex` per line: the `Regex` was about a
    /// sixth of a `woodcase set` on `woodcase-app.pen` (see <doc:WoodcasePerformance>).
    private static func tightenKeySeparators(in json: String) -> String {
        let bytes = Array(json.utf8)
        var output: [UInt8] = []
        output.reserveCapacity(bytes.count)
        var lineStart = 0
        while lineStart <= bytes.count {
            let lineEnd = bytes[lineStart...].firstIndex(of: UInt8(ascii: "\n")) ?? bytes.count
            if let keyEnd = keyEnd(in: bytes, from: lineStart, to: lineEnd) {
                output.append(contentsOf: bytes[lineStart ..< keyEnd])
                output.append(contentsOf: [UInt8(ascii: ":"), UInt8(ascii: " ")])
                output.append(contentsOf: bytes[(keyEnd + 3) ..< lineEnd])
            } else {
                output.append(contentsOf: bytes[lineStart ..< lineEnd])
            }
            if lineEnd < bytes.count {
                output.append(UInt8(ascii: "\n"))
            }
            lineStart = lineEnd + 1
        }
        return String(decoding: output, as: UTF8.self)
    }

    /// Where a line's leading key string ends, when ` : ` follows it.
    ///
    /// - Parameters:
    ///   - bytes: The whole text.
    ///   - start: The line's first byte.
    ///   - end: One past its last.
    /// - Returns: The index just past the key's closing quote, or `nil` when the line
    ///   does not open with a string followed by ` : `.
    private static func keyEnd(in bytes: [UInt8], from start: Int, to end: Int) -> Int? {
        var index = start
        while index < end, bytes[index] == UInt8(ascii: " ") || (9 ... 13).contains(bytes[index]) {
            index += 1
        }
        guard index < end, bytes[index] == UInt8(ascii: "\"") else { return nil }
        index += 1
        while index < end {
            switch bytes[index] {
            case UInt8(ascii: "\\"):
                index += 2
            case UInt8(ascii: "\""):
                let separator = index + 1
                guard separator + 3 <= end,
                      bytes[separator] == UInt8(ascii: " "),
                      bytes[separator + 1] == UInt8(ascii: ":"),
                      bytes[separator + 2] == UInt8(ascii: " ")
                else { return nil }
                return separator
            default:
                index += 1
            }
        }
        return nil
    }
}
