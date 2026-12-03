//
//  PenBoardReadingOrderTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// ``PenBoardSelection/first``'s rule: the topmost board's row, then its leftmost board.
@Suite("Board reading order")
struct PenBoardReadingOrderTests {
    /// A board anchored at (`x`, `y`), `height` tall.
    private struct Box {
        let id: String
        let x: Double
        let y: Double
        let height: Double
    }

    /// The first board of `boxes`, each laid out at its own height.
    private func first(_ boxes: [Box]) throws -> String? {
        let children: [[String: Any]] = boxes.map { box in
            ["type": "frame", "id": box.id, "x": box.x, "y": box.y, "width": 100, "height": box.height, "layout": "none"]
        }
        let document = try PenParser.parse(JSONSerialization.data(withJSONObject: ["version": "2.20", "children": children]))
        let heights = Dictionary(uniqueKeysWithValues: boxes.map { ($0.id, $0.height) })
        return PenBoardSelection.firstInReadingOrder(of: document.firstPageChildren) { heights[$0.id] ?? 0 }?.id
    }

    @Test("No boards have no first")
    func noBoards() throws {
        #expect(try first([]) == nil)
    }

    @Test("In a grid, the top-left board is first, whatever the document order")
    func gridTopLeft() throws {
        let boxes = [
            Box(id: "bottom-left", x: 0, y: 200, height: 100), Box(id: "top-right", x: 200, y: 0, height: 100),
            Box(id: "top-left", x: 0, y: 0, height: 100), Box(id: "bottom-right", x: 200, y: 200, height: 100),
        ]
        #expect(try first(boxes) == "top-left")
    }

    @Test("A board a few points lower but overlapping the topmost's extent shares its row and wins on the left")
    func outOfLineBoardSharesTheRow() throws {
        let boxes = [Box(id: "topmost", x: 400, y: 0, height: 80), Box(id: "lower-left", x: 0, y: 10, height: 60)]
        #expect(try first(boxes) == "lower-left")
    }

    @Test("A board starting below the topmost's bottom edge is the next row, even far to the left")
    func boardBelowTheExtentIsTheNextRow() throws {
        let boxes = [Box(id: "next-row", x: -500, y: 80, height: 60), Box(id: "topmost", x: 400, y: 0, height: 80)]
        #expect(try first(boxes) == "topmost")
    }

    @Test("A tall topmost board's row holds everything beside it")
    func tallBoardRow() throws {
        let boxes = [Box(id: "tall", x: 300, y: 0, height: 2000), Box(id: "beside", x: 0, y: 1500, height: 100)]
        #expect(try first(boxes) == "beside")
    }

    @Test("Ties in y break on x, and ties in both on document order")
    func ties() throws {
        #expect(try first([Box(id: "right", x: 50, y: 0, height: 10), Box(id: "left", x: 0, y: 0, height: 10)]) == "left")
        #expect(try first([Box(id: "one", x: 0, y: 0, height: 10), Box(id: "two", x: 0, y: 0, height: 10)]) == "one")
    }

    @Test("Two boards in a row at the same x: the higher one is first")
    func sameXInRow() throws {
        let boxes = [Box(id: "topmost", x: 100, y: 0, height: 100), Box(id: "low", x: 0, y: 50, height: 10), Box(id: "high", x: 0, y: 20, height: 10)]
        #expect(try first(boxes) == "high")
    }

    @Test("Only the topmost board's height is asked for")
    func onlyTheTopmostIsLaidOut() throws {
        let document = try PenParser.parse(Data("""
        {"version": "2.20", "children": [
          {"type": "frame", "id": "low", "x": 0, "y": 500, "width": 10, "height": 10},
          {"type": "frame", "id": "top", "x": 50, "y": 0, "width": 10, "height": 10}
        ]}
        """.utf8))
        var asked: [String] = []
        _ = PenBoardSelection.firstInReadingOrder(of: document.firstPageChildren) { board in
            asked.append(board.id)
            return 10
        }
        #expect(asked == ["top"])
    }
}
