//
//  PenBoardSelection.swift
//  Woodcase
//

/// Which of a document's boards a render draws.
///
/// A board is a top-level frame of any page — a reusable definition placed in visible flow is one
/// too, as `shot`, `tree` and the viewer show it. Under a theme combination only the
/// boards ``ThemeCombination/frameMatches(theme:combination:)`` allows are eligible;
/// every selection chooses among those (``PenBoardRenderOptions/theme``).
public enum PenBoardSelection: Friendly {
    /// Every eligible board, page by page and in document order within one.
    case all

    /// The eligible boards with these ids, in the order given; an id that names no
    /// eligible board is skipped, and a repeated one drawn once.
    case ids([String])

    /// The first board in reading order — top row first, then left to right — which is
    /// what a person sees as first (Ben, 2026-10-29; the Finder thumbnail), on the first
    /// page that has an eligible board, as a file opens on its first page.
    ///
    /// Each board's top-left is its anchor, its own `x` and `y`. The **topmost** board
    /// has the smallest `y` (ties: the smaller `x`, then document order). The **first
    /// row** is every board whose top lies above the topmost board's bottom edge — whose
    /// vertical extent overlaps the topmost board's — so boards a few points out of line
    /// still share a row, and a tall board's row holds everything beside it. The first
    /// board is the row's leftmost (ties: the smaller `y`, then document order). Only the
    /// topmost board's height is needed, so only it and the first board are laid out.
    case first
}
