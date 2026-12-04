//
//  PageSlot.swift
//  WoodcaseViewer
//

import Elementary

/// The fixed place in the top bar where a file's page tabs live, drawn whether or not
/// there are tabs to show.
///
/// A file of one page draws no tabs, but it can grow a second while a viewer is open, and
/// a fragment swap needs an element to replace. So the bar always carries this one, and
/// `GET /files/{file}/pages` answers with it. The script reads two facts off it: which
/// page is on show (`data-current`, to notice that page was deleted) and how many boards
/// that page holds (`data-boards`, which is what an empty page waits on).
public struct PageSlot: HTML {
    /// Creates the slot.
    ///
    /// - Parameters:
    ///   - switcher: The tabs, or `nil` for a file of one page and for a bar over no file.
    ///   - boards: How many artboards the page on show holds, when the caller knows.
    public init(switcher: PageSwitcher?, boards: Int? = nil) {
        self.switcher = switcher
        self.boards = boards
    }

    /// The tabs, or `nil` when there is nothing to switch between.
    public let switcher: PageSwitcher?

    /// How many artboards the page on show holds, when the caller knows.
    public let boards: Int?

    public var body: some HTML {
        span(.id("v-pages"), .class("v-pages")) {
            if let switcher {
                switcher
            }
        }
        .attributes(.data("current", value: switcher?.current ?? ""), when: switcher != nil)
        .attributes(.data("boards", value: String(boards ?? 0)), when: boards != nil)
    }
}
