//
//  VariableFormatter.swift
//  WoodcaseCommandCore
//

import Foundation
import Woodcase

/// Renders a document's variables and theme axes, as rows and as JSON.
///
/// One row per value under a header row — a themed variable has a row per variant,
/// because a variable with four theme variants is four facts, not one — in the shape
/// every row listing shares: the type, how many nodes reference it, how many other
/// variables resolve through it, the theme pin, the value, and the name last, since the
/// name is the variable's address:
///
/// ```text
/// variables
/// type    refs  vars  theme       value            name
/// color   1     0     mode=light  #FFFFFF          bgColor
/// color   1     0     mode=dark   #1A1A1A          bgColor
/// color   1     0     *           #F0F0F0          bgColor
/// string  2     0     -           "Breaking News"  headline
///
/// axes
/// options     name
/// light,dark  mode
/// ```
///
/// Cells follow ``Woodcase/RowCell``'s rule: a value with a space is JSON-quoted. `-` in
/// the theme cell is a variable with one plain value; `*` is a themed variable's variant
/// with no `theme`: the value the resolver falls back to. Variants keep the order the
/// file stores them in, since that is the order the resolver reads them in. Every
/// mutating `vars` verb prints its result through the same rows, so what a write answers
/// with is what the next `vars` will show.
enum VariableFormatter {
    /// Everything `vars` reports about a document.
    struct Listing: Friendly {
        /// Creates a listing.
        ///
        /// - Parameters:
        ///   - variables: One row per variable, sorted by name.
        ///   - axes: One row per theme axis, sorted by name.
        ///   - revision: The document revision this was read at.
        init(variables: [Row], axes: [Axis], documentRevision: String) {
            self.variables = variables
            self.axes = axes
            self.documentRevision = documentRevision
        }

        /// One row per variable, sorted by name.
        let variables: [Row]

        /// One row per theme axis, sorted by name.
        let axes: [Axis]

        /// The document revision this was read at, so a caller that reasons and then
        /// writes can say what it was looking at.
        let documentRevision: String
    }

    /// One variable.
    struct Row: Friendly {
        /// Creates a row.
        ///
        /// - Parameters:
        ///   - name: The variable's name, without the `$`.
        ///   - type: The type it declares.
        ///   - references: How many things mention it.
        ///   - values: Its variants, in the order the file stores them. A variable with
        ///     one plain value has a single variant whose `theme` is `nil`.
        init(name: String, type: PenVariableType, references: References, values: [PenThemedValue]) {
            self.name = name
            self.type = type
            self.references = references
            self.values = values
        }

        /// The variable's name, without the `$`.
        let name: String

        /// The type it declares.
        let type: PenVariableType

        /// How many things mention it.
        let references: References

        /// Its variants, in the order the file stores them.
        let values: [PenThemedValue]
    }

    /// How many things mention a variable.
    struct References: Friendly {
        /// Creates a count.
        ///
        /// - Parameter references: What the document's walk found, or `nil` for a
        ///   variable nothing mentions.
        init(_ references: VariableReferences?) {
            nodes = references?.nodeIDs.count ?? 0
            variables = references?.variableNames.count ?? 0
        }

        /// How many nodes bind a property to it.
        let nodes: Int

        /// How many other variables resolve through it.
        let variables: Int
    }

    /// One theme axis.
    struct Axis: Friendly {
        /// Creates an axis row.
        ///
        /// - Parameters:
        ///   - name: The axis name.
        ///   - options: Its options, in the order the file stores them — the first is
        ///     the one that is active when nothing pins the axis.
        init(name: String, options: [String]) {
            self.name = name
            self.options = options
        }

        /// The axis name.
        let name: String

        /// Its options, in file order.
        let options: [String]
    }

    // MARK: - Reading a document

    /// Everything `vars` reports about a document.
    ///
    /// - Parameter document: The document to read.
    /// - Returns: Its variables, its axes and its revision.
    static func listing(of document: EditableDocument) -> Listing {
        let index = document.variableReferences()
        let variables = (document.variables ?? [:])
            .sorted { $0.key < $1.key }
            .map { name, variable in
                Row(
                    name: name,
                    type: variable.type,
                    references: References(index[name]),
                    values: variants(of: variable.value)
                )
            }
        return Listing(variables: variables, axes: axes(of: document), documentRevision: document.documentRevision)
    }

    /// One variable's row, read from the document as it now stands.
    ///
    /// - Parameters:
    ///   - name: The variable to describe.
    ///   - document: The document holding it.
    /// - Returns: The row, or `nil` if the document does not define that name.
    static func row(for name: String, in document: EditableDocument) -> Row? {
        rows(for: [name], in: document).first
    }

    /// Several variables' rows, over **one** walk of the document.
    ///
    /// ``EditableDocument/variableReferences()`` re-encodes every node, so asking it
    /// once per name turns a seventeen-token write into seventeen walks. `vars list`
    /// already reads the whole index once; this is the same read, narrowed to the names
    /// a write touched.
    ///
    /// - Parameters:
    ///   - names: The variables to describe, in the order they should be reported.
    ///   - document: The document holding them.
    /// - Returns: One row per name the document defines, in the order given. A name the
    ///   document does not define is absent rather than empty.
    static func rows(for names: [String], in document: EditableDocument) -> [Row] {
        let index = document.variableReferences()
        return names.compactMap { name in
            guard let variable = document.variables?[name] else { return nil }
            return Row(
                name: name,
                type: variable.type,
                references: References(index[name]),
                values: variants(of: variable.value)
            )
        }
    }

    /// A document's theme axes, sorted by name.
    ///
    /// - Parameter document: The document to read.
    /// - Returns: One row per axis.
    static func axes(of document: EditableDocument) -> [Axis] {
        (document.themes ?? [:])
            .sorted { $0.key < $1.key }
            .map { Axis(name: $0.key, options: $0.value) }
    }

    // MARK: - Rendering

    /// The whole listing as rows.
    ///
    /// - Parameters:
    ///   - listing: What to render.
    ///   - fileName: The file's name, for the sentence a document with neither
    ///     variables nor axes gets — an empty listing is a true answer, not an error.
    /// - Returns: The text, with no trailing newline.
    static func text(_ listing: Listing, in fileName: String) -> String {
        var blocks: [String] = []
        if !listing.variables.isEmpty {
            blocks.append((["variables"] + lines(for: listing.variables)).joined(separator: "\n"))
        }
        if !listing.axes.isEmpty {
            blocks.append((["axes"] + lines(for: listing.axes)).joined(separator: "\n"))
        }
        let header = "docrev \(listing.documentRevision)"
        guard !blocks.isEmpty else { return header + "\nNo variables or theme axes in \(fileName)." }
        return header + "\n" + blocks.joined(separator: "\n\n")
    }

    /// The header row and one row per variant.
    ///
    /// - Parameter rows: The variables to render.
    /// - Returns: The header line and one line per variant; none for no variables.
    static func lines(for rows: [Row]) -> [String] {
        guard !rows.isEmpty else { return [] }
        let table = rows.flatMap { row -> [[String]] in
            let plain = row.values.count == 1 && row.values.first?.theme == nil
            return row.values.map { variant in
                [
                    row.type.rawValue,
                    String(row.references.nodes),
                    String(row.references.variables),
                    plain ? RowCell.absent : RowCell.text(pin(row: variant.theme)),
                    RowCell.text(display(variant.value)),
                    RowCell.text(row.name),
                ]
            }
        }
        return AlignedTable.text([["type", "refs", "vars", "theme", "value", "name"]] + table)
            .components(separatedBy: "\n")
    }

    /// The header row and one row per axis.
    ///
    /// - Parameter axes: The axes to render.
    /// - Returns: The header line and one line per axis — its options joined by commas,
    ///   then its name; none for no axes.
    static func lines(for axes: [Axis]) -> [String] {
        guard !axes.isEmpty else { return [] }
        let table = axes.map { [RowCell.text($0.options.joined(separator: ",")), RowCell.text($0.name)] }
        return AlignedTable.text([["options", "name"]] + table).components(separatedBy: "\n")
    }

    /// Anything `vars` answers with, as JSON.
    ///
    /// - Parameter value: The report to encode.
    /// - Returns: Pretty-printed JSON with sorted keys, so a golden test can pin it.
    /// - Throws: Whatever `JSONEncoder` throws.
    static func json(_ value: some Encodable) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]
        return try String(decoding: encoder.encode(value), as: UTF8.self)
    }

    /// A value as it appears in a row.
    ///
    /// - Parameter value: The stored value.
    /// - Returns: Its plainest readable form — a string unquoted, a whole number
    ///   without a decimal point.
    static func display(_ value: AnyCodable) -> String {
        switch value {
        case .null: "null"
        case let .bool(flag): flag ? "true" : "false"
        case let .int(number): String(number)
        case let .double(number): Int(exactly: number).map(String.init) ?? String(number)
        case let .string(text): text
        case let .array(items): "[" + items.map(display).joined(separator: ", ") + "]"
        case let .dictionary(entries):
            "{" + entries.keys.sorted().map { "\($0): \(display(entries[$0] ?? .null))" }
                .joined(separator: ", ") + "}"
        }
    }

    /// A variant's theme pin as it appears in a row.
    ///
    /// - Parameter theme: The axes and options this variant is for, or `nil` for the
    ///   default.
    /// - Returns: `axis=option` pairs sorted by axis and joined by commas, or `*`.
    static func pin(row theme: [String: String]?) -> String {
        guard let theme, !theme.isEmpty else { return "*" }
        return theme.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: ",")
    }

    /// A reference count as a sentence says it — the line a `vars set` over an existing
    /// name prints; the rows carry the two numbers in cells of their own.
    ///
    /// - Parameter references: The counts.
    /// - Returns: `"2 refs"`, and `"2 refs, 1 var"` when other variables resolve
    ///   through it — the second number matters because removing the variable breaks
    ///   those too.
    static func text(for references: References) -> String {
        var text = "\(references.nodes) " + (references.nodes == 1 ? "ref" : "refs")
        if references.variables > 0 {
            text += ", \(references.variables) " + (references.variables == 1 ? "var" : "vars")
        }
        return text
    }

    // MARK: - Private

    /// A variable's value as the list of variants a row shows.
    private static func variants(of value: PenVariableValue) -> [PenThemedValue] {
        switch value {
        case let .simple(plain): [PenThemedValue(value: plain, theme: nil)]
        case let .themed(variants): variants
        }
    }
}
