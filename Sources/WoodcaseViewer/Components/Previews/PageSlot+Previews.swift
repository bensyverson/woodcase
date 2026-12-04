//
//  PageSlot+Previews.swift
//  WoodcaseViewer
//

import Foundation

public extension PageSlot {
    /// The slot with tabs in it, and the empty one a file of one page carries.
    static let previews = PreviewComponent(
        slug: "page-slot",
        title: "Page slot",
        blurb: "The top bar's fixed place for the page tabs, so a one-page file can grow tabs live.",
        source: "Sources/WoodcaseViewer/Components/PageSlot.swift",
        states: [
            PreviewState(
                slug: "with-tabs",
                name: "Two pages, the first showing",
                note: "Wraps the switcher and names the page on show and how many boards it holds; the script swaps the whole slot when a change lists different pages.",
                frame: .strip
            ) {
                PageSlot(
                    switcher: PageSwitcher(
                        file: "a1b2c3",
                        entries: [
                            PageSwitcher.Entry(page: CanvasPage(id: "Home", name: "Home"), boards: 4),
                            PageSwitcher.Entry(page: CanvasPage(id: "Parts", name: "Parts"), boards: 2),
                        ],
                        current: "Home"
                    ),
                    boards: 4
                )
            },
            PreviewState(
                slug: "no-tabs",
                name: "A file of one page",
                note: "Draws no tabs, but still names the page on show, so a page inserted ahead of it cannot be mistaken for it; kept so a second page has somewhere to appear.",
                frame: .strip
            ) {
                PageSlot(
                    switcher: PageSwitcher(
                        file: "a1b2c3",
                        entries: [PageSwitcher.Entry(page: CanvasPage(id: "Home", name: "Home"), boards: 4)],
                        current: "Home"
                    ),
                    boards: 4
                )
            },
        ]
    )
}
