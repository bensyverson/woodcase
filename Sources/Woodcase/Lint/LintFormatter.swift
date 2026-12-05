//
//  LintFormatter.swift
//  Woodcase
//

import Foundation

/// Renders ``LintFinding`` values: one row each for reading, and the JSON array for
/// parsing.
///
/// ## The text form
///
/// ```text
/// severity  check  message  path  id
/// warning  pipeline  "[migration] Format version 2.13 has never been observed"  -  -
/// error  broken-ref  "is an instance of `Cmp09`, which this document …"  Board/Chip  Chi01
/// warning  clipped  "20,80 160×24 sits partly outside Card (200×100)."  Card/Title  x9Kqp
/// ```
///
/// A header row, then severity and check id first, so `lint … | grep '^error'` and
/// `grep ' clipped '` both work; then the sentence, then the node's address last — its
/// name path, then its id — the shape every row listing shares. Cells follow
/// ``RowCell``'s rule, so the sentence is JSON-quoted and a finding about the document
/// rather than a node has `-` for both its path and its id. The cells are joined by two
/// spaces and deliberately *not* padded — a finding's row is the same bytes whatever
/// else the run found, and no row is padded to the longest sentence.
public enum LintFormatter {
    /// The header row's cells.
    public static let header = ["severity", "check", "message", "path", "id"]

    /// Renders findings as a header row and one row each.
    ///
    /// - Parameter findings: The findings, in the order they should appear.
    /// - Returns: The lines, with no trailing newline. Empty for no findings — a clean
    ///   file says nothing at all, not even the header.
    public static func text(_ findings: [LintFinding]) -> String {
        guard !findings.isEmpty else { return "" }
        return AlignedTable.text([header] + findings.map(cells), aligned: false)
    }

    /// Renders one finding as its row alone, with no header: the line a write prints on
    /// standard error for an overlap it created, recognizably the row `lint` prints for
    /// the same finding.
    ///
    /// - Parameter finding: The finding.
    /// - Returns: The row, with no trailing newline.
    public static func row(_ finding: LintFinding) -> String {
        AlignedTable.text([cells(finding)], aligned: false)
    }

    /// Renders findings as the `--json` array: pretty-printed, keys sorted.
    ///
    /// The elements are ``LintFinding`` itself, so the producer and any consumer share
    /// one struct and the wire shape cannot drift.
    ///
    /// - Parameter findings: The findings, in the order they should appear.
    /// - Returns: The JSON text of the array; `"[]"` for no findings.
    /// - Throws: Whatever `JSONEncoder` throws for a value it cannot encode.
    public static func json(_ findings: [LintFinding]) throws -> String {
        guard !findings.isEmpty else { return "[]" }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]
        return try String(decoding: encoder.encode(findings), as: UTF8.self)
    }

    /// One finding's cells: severity, check, message, path, id.
    private static func cells(_ finding: LintFinding) -> [String] {
        [
            finding.severity.rawValue,
            finding.check.rawValue,
            RowCell.text(finding.message),
            RowCell.text(finding.path),
            RowCell.text(finding.nodeID),
        ]
    }
}
