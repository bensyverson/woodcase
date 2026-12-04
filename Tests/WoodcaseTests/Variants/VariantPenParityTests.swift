//
//  VariantPenParityTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Expansion and layout of every variant probe against Pen's own, node by node with
/// instances expanded: which variant each ref draws, what overrides reach it, and where
/// everything lands. See `project/2026-12-03-pen-variants.md`.
struct VariantPenParityTests {
    private static let tolerance = 0.01

    @Test("Every node of every probe matches Pen's", arguments: VariantProbe.names)
    func matchesPen(probe: String) throws {
        let pen = try VariantProbe.penRows(probe)
        let ours = try VariantProbe.woodcaseRows(probe)
        // A board's rows run to the next board's, so one wrong variant does not shift
        // every later comparison.
        let penBoards = Self.boards(pen)
        let ourBoards = Self.boards(ours)
        #expect(ourBoards.map(\.id) == penBoards.map(\.id))
        let mine = Dictionary(ourBoards.map { ($0.id, $0.rows) }) { first, _ in first }
        for board in penBoards {
            let got = mine[board.id] ?? []
            #expect(got.map(\.type) == board.rows.map(\.type), "\(board.id): types")
            for (want, have) in zip(board.rows, got) {
                // Pen gives a node an instance writes into a slot its bare id.
                #expect(have.id == want.id || have.id.hasSuffix("/\(want.id)"), "\(board.id): \(have.id) for \(want.id)")
                #expect(
                    abs(have.width - want.width) < Self.tolerance && abs(have.height - want.height) < Self.tolerance
                        && abs(have.x - want.x) < Self.tolerance && abs(have.y - want.y) < Self.tolerance,
                    "\(want.id): got \(have.x),\(have.y) \(have.width)x\(have.height), Pen \(want.x),\(want.y) \(want.width)x\(want.height)"
                )
                #expect(have.fill == want.fill, "\(want.id): fill \(have.fill ?? "none"), Pen \(want.fill ?? "none")")
            }
        }
    }

    /// The rows split at each top-level node: an id with no slash whose rows follow it.
    private static func boards(_ rows: [VariantProbe.Row]) -> [(id: String, rows: [VariantProbe.Row])] {
        var boards: [(id: String, rows: [VariantProbe.Row])] = []
        let tops = topLevelIDs
        for row in rows {
            if tops.contains(row.id) {
                boards.append((row.id, [row]))
            } else if !boards.isEmpty {
                boards[boards.count - 1].rows.append(row)
            }
        }
        return boards
    }

    /// Every id any probe puts directly on a page.
    private static var topLevelIDs: Set<String> {
        Set(VariantProbe.names.flatMap { (try? VariantProbe.document($0).allPageChildren.map(\.id)) ?? [] })
    }
}
