//
//  TreeFormatter.swift
//  Woodcase
//

import Foundation

/// Renders ``TreeRow`` values: a terse aligned outline for reading, and the JSON
/// report for parsing.
///
/// ## The text form
///
/// A header row naming the columns, then one line per row, columns padded to the
/// widest cell and joined by two spaces:
///
/// ```text
/// name         type       rect           flags     id
/// Card         frame      0,0,200×100    -         Card1
///   fits       rectangle  10,10,50×50    -         Fit01
///   overflows  rectangle  160,20,80×40   ⚠partial  Ovr01
///   #Out01     rectangle  260,120,20×20  ⚠clipped  Out01
/// ```
///
/// The columns are the name indented by depth, the type, the rect as `x,y,w×h`, the
/// flags, any `--props` columns, and the id. The name leads so that a row's depth is its
/// leading indentation: were a variable-width column first, depth would be the gap
/// after it, and a reader that sees runs of spaces rather than aligned columns — an
/// agent — would have to do arithmetic to recover the tree. The id is always last.
///
/// Every cell follows ``RowCell``'s rule: a name with a space prints JSON-quoted after
/// its indentation (`  "banking-home / Dark"`), `-` is absent, and no other cell holds
/// whitespace — so a row splits on runs of spaces into exactly the header's columns
/// (``RowCell/cells(in:)``), and the padding between cells means nothing.
///
/// A `*` before the name marks a reusable component definition; an unnamed node shows
/// its id marker (`#Out01`), which is also what its address uses. The flags cell joins
/// with commas whichever of these apply, or is `-`: `+N` counts children the listing left
/// out (a depth limit, or an unexpanded instance), `1run` / `3runs` marks a text styled
/// by runs (<doc:PenRichText>) and `⚠stale-runs` one whose runs were made for other
/// words, `Start.bottom→Below.left` names a connection's ends, and `⚠partial` /
/// `⚠clipped` marks a node that falls outside its parent. No line ever ends in a space,
/// so the output is byte-stable.
///
/// A property column prints the value in the form `set` takes back
/// (``RowCell/value(_:)``): `\$24,562.80` is the escaped literal as stored, a string
/// with spaces is JSON-quoted, and copying the cell into `set … key=<cell>` writes the
/// value it came from.
///
/// ## Coordinates
///
/// The rect column is parent-relative, the layout engine's own convention: only a
/// top-level node's rect is in canvas coordinates. Pass `absolute: true` and the same
/// column carries ``TreeRow/absRect`` instead — document space at every depth — and
/// its header reads `absRect` so the two forms cannot be confused
/// in a saved transcript. The JSON report needs no flag: every row carries both.
public enum TreeFormatter {
    /// What the rows of a listing are, which decides how depth and hidden children
    /// show in the text form.
    public enum Listing: String, Codable, Hashable, Sendable {
        /// A walk of a subtree, in order: depth is the name's leading indentation, and
        /// a row whose children the walk left out counts them (`+N`).
        case outline
        /// Rows picked from anywhere in the document, as `find` picks them: printed
        /// flush, since neighboring rows need not be parent and child, and with no
        /// hidden-children count, since every row hides the rest of its subtree.
        case selection
    }

    /// Renders rows as the aligned text outline.
    ///
    /// - Parameters:
    ///   - rows: The rows to render, in the order they should appear.
    ///   - properties: Property paths to add as columns between the flags and the id,
    ///     in the order given.
    ///   - absolute: Whether the rect column carries ``TreeRow/absRect`` — document
    ///     space — rather than ``TreeRow/rect``. The column keeps its name and its
    ///     place either way: one listing is in one coordinate system, so a reader
    ///     never has to work out which number is which.
    ///   - listing: Whether the rows are a walk (``Listing/outline``) or picked from
    ///     anywhere (``Listing/selection``).
    ///   - pages: The pages the rows are headed by, one `page` line before each page's rows
    ///     (``TreeView/pageHeadings(of:root:page:)``). A walk lists every one of them, a
    ///     selection only those it has rows from.
    /// - Returns: The header row and the outline, with no trailing newline. Empty for
    ///   no rows and no pages.
    public static func text(
        _ rows: [TreeRow],
        properties: [String] = [],
        absolute: Bool = false,
        listing: Listing = .outline,
        pages: [TreeReport.Page] = []
    ) -> String {
        guard !rows.isEmpty || !pages.isEmpty else { return "" }

        var table: [[String]] = [["name", "type", absolute ? "absRect" : "rect", "flags"] + properties + ["id"]]
        var headings = pages[...]
        // Heads every page up to the one with this id, or all that are left for `nil`.
        func head(through pageID: String?) {
            while let page = headings.first {
                if pageID != nil, !headings.contains(where: { $0.id == pageID }) {
                    return
                }
                headings.removeFirst()
                if listing == .outline || page.id == pageID {
                    table.append(heading(page, properties: properties))
                }
                if page.id == pageID {
                    return
                }
            }
        }
        for (index, row) in rows.enumerated() {
            if let pageID = row.page {
                head(through: pageID)
            }
            table.append(cells(
                for: row,
                depth: listing == .outline ? row.depth : 0,
                hidesChildren: listing == .outline && hidesChildren(at: index, in: rows),
                properties: properties,
                absolute: absolute
            ))
        }
        head(through: nil)
        return AlignedTable.text(table)
    }

    /// Renders rows as the `--json` report: pretty-printed, keys sorted, the document
    /// revision alongside.
    ///
    /// - Parameters:
    ///   - rows: The rows to render.
    ///   - documentRevision: The document revision the rows were read at
    ///     (``EditableDocument/documentRevision``).
    ///   - pages: The pages the read covers, in a document of several.
    /// - Returns: The JSON text of a ``TreeReport``.
    /// - Throws: Whatever `JSONEncoder` throws for a value that cannot be encoded.
    public static func json(_ rows: [TreeRow], documentRevision: String, pages: [TreeReport.Page] = []) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]
        let data = try encoder.encode(TreeReport(documentRevision: documentRevision, rows: rows, pages: pages.isEmpty ? nil : pages))
        return String(decoding: data, as: UTF8.self)
    }

    // MARK: - Cells

    /// The line that heads one page's rows.
    private static func heading(_ page: TreeReport.Page, properties: [String]) -> [String] {
        let name = page.name.flatMap { $0.isEmpty ? nil : $0 } ?? NodeAddress.marker(forID: page.id)
        return [RowCell.text(name), "page", RowCell.absent, RowCell.absent]
            + properties.map { _ in RowCell.absent } + [page.id]
    }

    /// Whether the row at `index` has children that this listing does not show.
    ///
    /// The listing itself is the evidence: a row's children were shown when the next
    /// row sits one level deeper.
    private static func hidesChildren(at index: Int, in rows: [TreeRow]) -> Bool {
        guard rows[index].childCount > 0 else { return false }
        let next = index + 1
        return next >= rows.count || rows[next].depth <= rows[index].depth
    }

    /// One row's cells, in column order.
    private static func cells(
        for row: TreeRow,
        depth: Int,
        hidesChildren: Bool,
        properties: [String],
        absolute: Bool
    ) -> [String] {
        let indent = String(repeating: " ", count: depth * 2)
        let label = (row.isReusable ? "*" : "") + (row.name ?? NodeAddress.marker(forID: row.id))
        let columns = properties.map { path in RowCell.value(row.properties?[path]) }
        return [indent + RowCell.text(label), row.type, rect(absolute ? row.absRect : row.rect),
                flags(for: row, hidesChildren: hidesChildren)] + columns + [row.id]
    }

    /// The flags cell: every marker that applies, joined by commas, or `-`.
    private static func flags(for row: TreeRow, hidesChildren: Bool) -> String {
        var flags: [String] = []
        if hidesChildren {
            flags.append("+\(row.childCount)")
        }
        if let spans = row.spans {
            flags.append(spans.isStale ? "⚠stale-runs" : spans.runs == 1 ? "1run" : "\(spans.runs)runs")
        }
        if let ends = row.connection {
            flags.append("\(ends.source.path).\(ends.source.anchor)→\(ends.target.path).\(ends.target.anchor)")
        }
        switch row.clip {
        case .none: break
        case .partial: flags.append("⚠partial")
        case .full: flags.append("⚠clipped")
        }
        return RowCell.text(flags.isEmpty ? nil : flags.joined(separator: ","))
    }

    /// A rect as `x,y,w×h`, or `-` when the layout engine produced none.
    private static func rect(_ rect: PenRect?) -> String {
        guard let rect else { return RowCell.absent }
        return "\(number(rect.x)),\(number(rect.y)),\(number(rect.width))×\(number(rect.height))"
    }

    /// A number with no decimal point when it is integral, and two places when it is not.
    static func number(_ value: Double) -> String {
        guard value.isFinite else { return value.isNaN ? "nan" : (value > 0 ? "inf" : "-inf") }
        guard value.rounded() == value, abs(value) < 1e15 else { return String(format: "%.2f", value) }
        return String(Int64(value))
    }

    /// A string with its line breaks and tabs escaped, so a value can never split a row.
    static func oneLine(_ text: String) -> String {
        text
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\r\n", with: "\\n")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\r", with: "\\n")
            .replacingOccurrences(of: "\t", with: "\\t")
    }
}
