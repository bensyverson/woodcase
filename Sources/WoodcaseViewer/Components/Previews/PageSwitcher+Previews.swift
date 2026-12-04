//
//  PageSwitcher+Previews.swift
//  WoodcaseViewer
//

import Foundation

public extension PageSwitcher {
    /// The switcher on a file of several pages, and on one of a single page.
    static let previews = PreviewComponent(
        slug: "page-switcher",
        title: "Page switcher",
        blurb: "Lists a file's document pages as tabs and marks the one on screen.",
        source: "Sources/WoodcaseViewer/Components/PageSwitcher.swift",
        states: [
            PreviewState(
                slug: "several-pages",
                name: "Three pages, the second showing",
                note: "Each tab is a link to that page's map and carries its artboard count; the current one is outlined and marked aria-current. A page with no artboards is still listed, at 0.",
                frame: .strip
            ) {
                PageSwitcher(
                    file: "a1b2c3",
                    entries: [
                        Entry(page: CanvasPage(id: "Home", name: "Home"), boards: 4),
                        Entry(page: CanvasPage(id: "Parts", name: "Parts"), boards: 2),
                        Entry(page: CanvasPage(id: "Empty", name: "Scratch"), boards: 0),
                    ],
                    current: "Parts"
                )
            },
            PreviewState(
                slug: "unnamed-page",
                name: "A page with no name",
                note: "The id stands in for a name a file never wrote, so a tab is never blank.",
                frame: .strip
            ) {
                PageSwitcher(
                    file: "a1b2c3",
                    entries: [
                        Entry(page: CanvasPage(id: "Home", name: "Home"), boards: 1),
                        Entry(page: CanvasPage(id: "pgK3x"), boards: 1),
                    ],
                    current: "Home"
                )
            },
            PreviewState(
                slug: "one-page",
                name: "A file of one page",
                note: "Draws nothing: a file of one page looks as it did before pages were listed.",
                frame: .strip
            ) {
                PageSwitcher(
                    file: "a1b2c3",
                    entries: [Entry(page: CanvasPage(id: "Home", name: "Home"), boards: 3)],
                    current: "Home"
                )
            },
        ]
    )
}
