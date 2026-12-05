//
//  RowCellReviewProbeTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Review probes for the cell rule (3HsmAU): a cell any name or value prints as must split
/// back out of its row whole, and no cell may break the row across lines.
struct RowCellReviewProbeTests {
    @Test(
        "A name that opens with a combining mark reads back whole",
        arguments: ["\u{301}abc", "\u{200D}x", "\u{FE0F}y", "\u{20E3}"]
    )
    func leadingCombiningMarkRoundTrips(name: String) {
        let row = AlignedTable.text([["frame", RowCell.text(name), "Id001"]], aligned: false)
        let cells = RowCell.cells(in: row)
        #expect(cells == ["frame", name, "Id001"], "printed \(row.debugDescription)")
    }

    @Test(
        "No cell holds a character a line reader breaks on",
        arguments: ["a\u{2028}b", "a\u{2029}b", "a\u{85}b", "a\u{0B}b", "a\u{0C}b", "a\r\nb"]
    )
    func noCellBreaksTheLine(text: String) {
        let cells = [RowCell.text(text), RowCell.value(.string(text)), RowCell.value(.array([.string(text)]))]
        for cell in cells {
            #expect(!cell.contains { $0.isNewline }, "\(text.debugDescription) printed \(cell.debugDescription)")
            #expect(RowCell.cells(in: "x  \(cell)  y").count == 3, "printed \(cell.debugDescription)")
        }
        #expect(RowCell.cells(in: "x  \(RowCell.text(text))  y")[1] == text)
    }
}
