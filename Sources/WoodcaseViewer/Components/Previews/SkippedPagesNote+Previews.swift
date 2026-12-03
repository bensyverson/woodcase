//
//  SkippedPagesNote+Previews.swift
//  WoodcaseViewer
//

import Foundation
import Woodcase

public extension SkippedPagesNote {
    /// The note on a file of several pages. A file of one page draws nothing.
    static let previews = PreviewComponent(
        slug: "skipped-pages-note",
        title: "Skipped pages note",
        blurb: "Says the viewer shows only a file's first page.",
        source: "Sources/WoodcaseViewer/Components/SkippedPagesNote.swift",
        states: [
            PreviewState(
                slug: "several-pages",
                name: "A file of several pages",
                note: "Muted and short; the whole sentence, with the page names, is on hover.",
                frame: .strip
            ) { SkippedPagesNote("This document has 2 pages (\"Home\", \"Parts\").") },
        ]
    )
}
