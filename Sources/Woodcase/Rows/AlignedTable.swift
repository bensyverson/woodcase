//
//  AlignedTable.swift
//  Woodcase
//

import Foundation

/// Lays a table of cells out as text: cells joined by two spaces, padded to their
/// column's width when aligned, and no line ending in a space, so the bytes are stable.
///
/// The one layout every row listing shares — ``TreeFormatter``, ``LintFormatter``,
/// ``PenNoteBoardFormatter`` and the CLI's `vars`, `activity` and `undo` rows — so they
/// read alike. The cells arrive already encoded by ``RowCell``: padding is only ever
/// cosmetic, and a reader splits on runs of spaces whether or not a table was aligned.
///
/// ```swift
/// AlignedTable.text([["name", "id"], ["Card", "Card1"]])
/// // name  id
/// // Card  Card1
/// ```
public enum AlignedTable {
    /// Lays the rows out, never leaving a trailing space.
    ///
    /// - Parameters:
    ///   - table: The rows of cells, the header first; a short row is padded.
    ///   - aligned: Whether to pad every cell to its column's width. A listing whose
    ///     rows arrive one at a time (`activity --follow`), or whose free-text column
    ///     would pad every other row to its longest sentence (`lint`), passes `false`,
    ///     so a row is the same bytes whatever else the listing holds.
    /// - Returns: The lines, joined by newlines, with no trailing newline.
    public static func text(_ table: [[String]], aligned: Bool = true) -> String {
        let columnCount = table.map(\.count).max() ?? 0
        let widths = (0 ..< columnCount).map { column in
            aligned ? table.map { $0.indices.contains(column) ? $0[column].count : 0 }.max() ?? 0 : 0
        }

        return table
            .map { row in
                let cells = widths.indices.compactMap { column -> String? in
                    guard aligned || row.indices.contains(column) else { return nil }
                    let cell = row.indices.contains(column) ? row[column] : ""
                    return cell + String(repeating: " ", count: max(0, widths[column] - cell.count))
                }
                var line = cells.joined(separator: "  ")
                while line.hasSuffix(" ") {
                    line.removeLast()
                }
                return line
            }
            .joined(separator: "\n")
    }
}
