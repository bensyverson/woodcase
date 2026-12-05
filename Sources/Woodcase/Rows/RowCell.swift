//
//  RowCell.swift
//  Woodcase
//

import Foundation

/// The one cell rule every row listing shares, so that a row splits the same way in
/// `tree`, `find`, `lint`, `vars`, `activity` and `undo`.
///
/// | The value | The cell |
/// |---|---|
/// | absent | `-` |
/// | holding whitespace | JSON-quoted: `"Good morning"` |
/// | the literal `-`, the empty string, or opening with `"` | JSON-quoted: `"-"`, `""` |
/// | anything else | bare, byte for byte: `Card`, `\$24,562.80` |
///
/// Outside a quoted cell no cell holds whitespace, so a reader splits a row on runs of
/// spaces, decodes the cells that open with `"` as JSON strings, and reads `-` as
/// absent; ``cells(in:)`` is that reader. Padding between cells carries no meaning —
/// only `tree`'s leading indentation does, and it sits outside the first cell.
///
/// A property value — `tree --props` — goes further, through ``value(_:)``: it prints
/// in the form `set`'s value rules take back, so copying a cell into
/// `set … key=<cell>` writes the value the cell came from.
///
/// ```swift
/// RowCell.text("banking-home / Dark")   // "\"banking-home / Dark\""
/// RowCell.text(nil)                     // "-"
/// RowCell.value(.string("240"))         // "\"240\"" — bare, it would write a number
/// ```
public enum RowCell {
    /// The cell an absent value prints as.
    public static let absent = "-"

    /// A text value as a cell.
    ///
    /// - Parameter value: The value, or `nil` for absent.
    /// - Returns: `-` for `nil`; the value JSON-quoted when it holds whitespace, is the
    ///   literal `-`, is empty or opens with `"`; otherwise the value itself.
    public static func text(_ value: String?) -> String {
        guard let value else { return absent }
        return needsQuoting(value) ? quoted(value) : value
    }

    /// Reads a row back into its cells: the inverse of laying out ``text(_:)`` cells.
    ///
    /// Leading indentation is skipped, cells are split on runs of whitespace, a cell
    /// opening with `"` is decoded as the JSON string it is, and `-` reads as absent.
    ///
    /// - Parameter line: One row, as a listing printed it.
    /// - Returns: The cells in order, `nil` where the row says `-`.
    public static func cells(in line: String) -> [String?] {
        // Scalars, not characters: a cell opening with a combining mark would otherwise
        // join the space before it into one character and be read as padding.
        let scalars = line.unicodeScalars
        var cells: [String?] = []
        var index = scalars.startIndex
        while index < scalars.endIndex {
            if isWhitespace(scalars[index]) {
                index = scalars.index(after: index)
                continue
            }
            if scalars[index] == "\"" {
                let end = closingQuote(in: scalars, from: index)
                let literal = String(scalars[index ..< end])
                cells.append((try? JSONDecoder().decode(String.self, from: Data(literal.utf8))) ?? literal)
                index = end
                continue
            }
            let end = scalars[index...].firstIndex(where: isWhitespace) ?? scalars.endIndex
            let cell = String(scalars[index ..< end])
            cells.append(cell == absent ? nil : cell)
            index = end
        }
        return cells
    }

    // MARK: - Internal

    /// Whether a text value would read back as something else if printed bare.
    static func needsQuoting(_ value: String) -> Bool {
        value.isEmpty || value == absent || value.hasPrefix("\"") || value.unicodeScalars.contains(where: isWhitespace)
    }

    /// A string as a JSON string literal, slashes left alone, and the line breaks JSON
    /// leaves bare (U+0085, U+2028, U+2029) escaped, so a reader that splits lines on
    /// them still sees one row.
    static func quoted(_ value: String) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes]
        guard let data = try? encoder.encode(value) else { return "\"\"" }
        var cell = ""
        for scalar in String(decoding: data, as: UTF8.self).unicodeScalars {
            if Character(scalar).isNewline {
                cell += String(format: "\\u%04x", scalar.value)
            } else {
                cell.unicodeScalars.append(scalar)
            }
        }
        return cell
    }

    /// Whether a scalar separates cells: the Unicode `White_Space` property, judged one
    /// scalar at a time, as a reader splitting code points judges it.
    static func isWhitespace(_ scalar: Unicode.Scalar) -> Bool {
        scalar.properties.isWhitespace
    }

    // MARK: - Private

    /// The index just past the quote that closes the JSON string opening at `start`, or
    /// the end of the line for one left open.
    private static func closingQuote(
        in scalars: String.UnicodeScalarView,
        from start: String.UnicodeScalarView.Index
    ) -> String.UnicodeScalarView.Index {
        var index = scalars.index(after: start)
        var escaped = false
        while index < scalars.endIndex {
            let scalar = scalars[index]
            index = scalars.index(after: index)
            if escaped {
                escaped = false
            } else if scalar == "\\" {
                escaped = true
            } else if scalar == "\"" {
                return index
            }
        }
        return scalars.endIndex
    }
}
