//
//  TreeFormatterTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

@MainActor
struct TreeFormatterTests {
    // MARK: - Helpers

    private enum FixtureLoadError: Error {
        case notFound(String)
    }

    private func document(_ fixture: String) throws -> EditableDocument {
        let base = (fixture as NSString).deletingPathExtension
        let ext = (fixture as NSString).pathExtension
        guard let url = Bundle.module.url(forResource: base, withExtension: ext, subdirectory: "Fixtures") else {
            throw FixtureLoadError.notFound(fixture)
        }
        return try EditableDocument(from: PenParser.parse(contentsOf: url))
    }

    // MARK: - Text

    /// The shape changed with the one cell rule (leaf 3HsmAU): markers left the name for
    /// a `flags` column and the rect lost its space, so no cell but a JSON-quoted one
    /// holds whitespace and a row splits on runs of spaces.
    @Test("The text form is byte-stable, name first, and flags both clip states in their own column")
    func textIsByteStable() throws {
        let rows = try TreeView.rows(of: document("tree-overflow.pen"))
        let expected = """
        name         type       rect           flags     id
        Card         frame      0,0,200×100    -         Card1
          fits       rectangle  10,10,50×50    -         Fit01
          overflows  rectangle  160,20,80×40   ⚠partial  Ovr01
          #Out01     rectangle  260,120,20×20  ⚠clipped  Out01
        """
        #expect(TreeFormatter.text(rows) == expected)
    }

    @Test("Depth is the line's leading indentation, whatever the type's width")
    func depthIsLeadingIndentation() throws {
        let rows = try TreeView.rows(of: document("tree-overflow.pen"))
        let lines = TreeFormatter.text(rows).split(separator: "\n").dropFirst()
        let indents = lines.map { $0.prefix { $0 == " " }.count }
        #expect(indents == rows.map { $0.depth * 2 })
    }

    /// Shape change (leaf 3HsmAU): see textIsByteStable.
    @Test("Property columns sit between the flags and the id, so the id is always last")
    func textWithPropertyColumns() throws {
        let rows = try TreeView.rows(of: document("tree-overflow.pen"), properties: ["kind.width"])
        let expected = """
        name         type       rect           flags     kind.width  id
        Card         frame      0,0,200×100    -         200         Card1
          fits       rectangle  10,10,50×50    -         50          Fit01
          overflows  rectangle  160,20,80×40   ⚠partial  80          Ovr01
          #Out01     rectangle  260,120,20×20  ⚠clipped  20          Out01
        """
        #expect(TreeFormatter.text(rows, properties: ["kind.width"]) == expected)
    }

    @Test("Every listing opens with a header row, and an absolute one says so")
    func headerRowIsAlwaysPrinted() throws {
        let rows = try TreeView.rows(of: document("tree-overflow.pen"))
        let relative = TreeFormatter.text(rows).split(separator: "\n")[0]
        let absolute = TreeFormatter.text(rows, absolute: true).split(separator: "\n")[0]
        #expect(relative.split(separator: " ") == ["name", "type", "rect", "flags", "id"])
        #expect(absolute.split(separator: " ") == ["name", "type", "absRect", "flags", "id"])
    }

    @Test("Children left out of the listing are counted on the row that hides them")
    func hiddenChildrenAreCounted() throws {
        let rows = try TreeView.rows(of: document("tree-overflow.pen"), depth: 0)
        // Shape change (leaf 3HsmAU): the count moved from the name to the flags column.
        #expect(TreeFormatter.text(rows) == """
        name  type   rect         flags  id
        Card  frame  0,0,200×100  +3     Card1
        """)
    }

    @Test("A collapsed instance and a component definition are both marked on the name")
    func instanceAndComponentMarkers() throws {
        let rows = try TreeView.rows(of: document("addressing.pen"), root: "Dashboard/Body")
        let text = TreeFormatter.text(rows)
        #expect(text.contains("ref"))
        #expect(text.contains("Nav  ") && text.contains("  +2  "))

        let component = try TreeView.rows(of: document("addressing.pen"), root: "Button", depth: 0)
        let row = try #require(TreeFormatter.text(component).split(separator: "\n").last)
        #expect(row.hasPrefix("*Button"))
        #expect(row.contains("  frame  "))
    }

    @Test("A selection prints flush, with no hidden-children count, since its rows are not a walk")
    func selectionIsFlush() throws {
        let all = try TreeView.rows(of: document("tree-overflow.pen"), depth: 0)
            + TreeView.rows(of: document("tree-overflow.pen")).filter { $0.id == "Out01" }
        // Shape change (leaf 3HsmAU): see textIsByteStable.
        #expect(TreeFormatter.text(all, listing: .selection) == """
        name    type       rect           flags     id
        Card    frame      0,0,200×100    -         Card1
        #Out01  rectangle  260,120,20×20  ⚠clipped  Out01
        """)
    }

    @Test("A name with spaces is JSON-quoted after the indentation, and every row reads back to the header's columns")
    func namesWithSpacesAreQuoted() throws {
        let rows = try TreeView.rows(of: document("banking.pen"), depth: 0)
        let lines = TreeFormatter.text(rows).split(separator: "\n").map(String.init)
        let dark = try #require(lines.first { $0.contains("YGJ0d") })
        #expect(dark.hasPrefix(#""banking-home / Dark"  "#))
        #expect(RowCell.cells(in: dark).prefix(2) == ["banking-home / Dark", "ref"])
        let width = RowCell.cells(in: lines[0]).count
        for line in lines {
            #expect(RowCell.cells(in: line).count == width, "short row: \(line)")
        }
    }

    @Test("A page heading fills the cells it has no value for with -, so it splits like any row")
    func pageHeadingHasNoEmptyCells() throws {
        let doc = try document("codegen-two-pages.pen")
        let rows = try TreeView.rows(of: doc, depth: 0)
        let pages = TreeView.pageHeadings(of: doc, root: nil, page: nil)
        let heading = try #require(TreeFormatter.text(rows, pages: pages).split(separator: "\n").first { $0.hasSuffix("pgLib") })
        #expect(RowCell.cells(in: String(heading)) == ["Library", "page", nil, nil, "pgLib"])
    }

    @Test("The text form never has a trailing space on a line")
    func noTrailingWhitespace() throws {
        let rows = try TreeView.rows(of: document("addressing.pen"), expandInstances: true)
        for line in TreeFormatter.text(rows).split(separator: "\n", omittingEmptySubsequences: false) {
            #expect(!line.hasSuffix(" "), "trailing space on: \(line)")
        }
    }

    // MARK: - JSON

    @Test("The JSON form carries the document revision and decodes back to the rows")
    func jsonRoundTrips() throws {
        let doc = try document("tree-overflow.pen")
        let rows = try TreeView.rows(of: doc, properties: ["kind.width"])
        let json = try TreeFormatter.json(rows, documentRevision: doc.documentRevision)

        let report = try JSONDecoder().decode(TreeReport.self, from: Data(json.utf8))
        #expect(report.documentRevision == doc.documentRevision)
        #expect(report.rows == rows)
    }

    @Test("The JSON form is pretty-printed with sorted keys")
    func jsonIsPrettySorted() throws {
        let doc = try document("tree-overflow.pen")
        let json = try TreeFormatter.json(TreeView.rows(of: doc), documentRevision: doc.documentRevision)

        #expect(json.contains("\n"))
        let addressIndex = try #require(json.range(of: "\"address\"")).lowerBound
        let clipIndex = try #require(json.range(of: "\"clip\"")).lowerBound
        let depthIndex = try #require(json.range(of: "\"depth\"")).lowerBound
        #expect(addressIndex < clipIndex)
        #expect(clipIndex < depthIndex)
        #expect(json.range(of: "\"documentRevision\"") != nil)
    }

    @Test("overflowAxes encodes in a canonical order, never Set's hash order")
    func overflowAxesJSONIsDeterministic() throws {
        let doc = try document("tree-overflow.pen")
        // Out01 overflows both axes; TreeView.rows(of:) recomputes the row — and its
        // overflow axes — fresh on every call, so 30 independent reads stand in for
        // "many fresh Sets" without needing 30 separate process launches.
        for _ in 0 ..< 30 {
            let rows = try TreeView.rows(of: doc)
            let json = try TreeFormatter.json(rows, documentRevision: doc.documentRevision)
            let object = try #require(
                JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]
            )
            let reportRows = try #require(object["rows"] as? [[String: Any]])
            let out01 = try #require(reportRows.first { $0["id"] as? String == "Out01" })
            let axes = try #require(out01["overflowAxes"] as? [String])
            #expect(axes == ["horizontal", "vertical"])
        }
    }
}
