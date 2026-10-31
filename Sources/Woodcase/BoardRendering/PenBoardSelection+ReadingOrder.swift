//
//  PenBoardSelection+ReadingOrder.swift
//  Woodcase
//

extension PenBoardSelection {
    /// The board ``first`` names: the topmost board, then the leftmost of its row.
    ///
    /// - Parameters:
    ///   - boards: The eligible boards, in document order.
    ///   - height: Lays a board out and returns its height; asked only of the topmost.
    /// - Returns: The first board, or `nil` when there are none.
    static func firstInReadingOrder(of boards: [PenNode], height: (PenNode) -> Double) -> PenNode? {
        let anchored = boards.enumerated().map { index, board in
            (board: board, x: board.common.x?.literalValue ?? 0, y: board.common.y?.literalValue ?? 0, index: index)
        }
        guard let topmost = anchored.min(by: { ($0.y, $0.x, $0.index) < ($1.y, $1.x, $1.index) }) else { return nil }
        let bottom = topmost.y + height(topmost.board)
        let row = anchored.filter { $0.index == topmost.index || $0.y < bottom }
        return row.min(by: { ($0.x, $0.y, $0.index) < ($1.x, $1.y, $1.index) })?.board
    }

    /// The topmost board: the smallest `y`, then the smallest `x`, then document order.
    ///
    /// - Parameter boards: The eligible boards, in document order.
    /// - Returns: The topmost board, or `nil` when there are none.
    static func topmost(of boards: [PenNode]) -> PenNode? {
        firstInReadingOrder(of: boards) { _ in 0 }
    }
}
