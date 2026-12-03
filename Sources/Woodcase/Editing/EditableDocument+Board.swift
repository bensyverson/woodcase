//
//  EditableDocument+Board.swift
//  Woodcase
//

import Foundation

public extension EditableDocument {
    /// The board under a point of the first page's canvas: ``board(at:onPage:)`` for the
    /// page a path that names none means.
    ///
    /// - Parameter point: A point on the first page's canvas.
    /// - Returns: The board's id, or `nil` over empty canvas.
    func board(at point: PenPoint) -> String? {
        board(at: point, onPage: firstPageID)
    }

    /// The board under a point of one page's canvas: the top-most top-level frame whose
    /// rect holds it, as a click there finds it — a component's own frame included — or
    /// `nil` over empty canvas.
    ///
    /// Only a frame is a board: a top-level group, instance, shape, text or note is
    /// passed over, so the board beneath one is found. Where boards overlap, the one
    /// drawn last — on top — wins. A rect holds its top and left edges, not its bottom
    /// and right, so two boards that touch never both hold a point. A board of another
    /// page, which shares this one's coordinates, is never answered.
    ///
    /// - Parameters:
    ///   - point: A point on the page's canvas.
    ///   - pageID: The page.
    /// - Returns: The board's id; `nil` for a page the document does not hold.
    func board(at point: PenPoint, onPage pageID: String) -> String? {
        RootOverlap.roots(in: self, pageID: pageID).last { root in
            guard case .frame? = nodes[root.id]?.kind else { return false }
            let rect = root.rect
            return point.x >= rect.x && point.x < rect.x + rect.width
                && point.y >= rect.y && point.y < rect.y + rect.height
        }?.id
    }
}
