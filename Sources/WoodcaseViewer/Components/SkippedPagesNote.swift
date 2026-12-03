//
//  SkippedPagesNote.swift
//  WoodcaseViewer
//

import Elementary

/// Says that the viewer shows only a file's first page, with the whole sentence on hover.
/// Draws nothing for a file of one page.
public struct SkippedPagesNote: HTML {
    /// Creates a note.
    ///
    /// - Parameter message: What was skipped, or `nil` when nothing was.
    public init(_ message: String?) {
        self.message = message
    }

    /// What was skipped, or `nil` when nothing was.
    public let message: String?

    public var body: some HTML {
        if let message {
            span(.class("v-pages-note"), .title(message)) { "first page only" }
        }
    }
}
