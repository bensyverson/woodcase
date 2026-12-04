//
//  PenDocument+SkippedContent.swift
//  Woodcase
//

import Foundation

/// What a document holds that this build reads but does not yet handle, said to whoever
/// parses it.
extension PenDocument {
    /// What a consumer that covers only the first page says about the others, or `nil`
    /// for a document of one page.
    var skippedPagesMessage: String? {
        guard pages.count > 1 else { return nil }
        let names = pages.map { "\"\($0.name ?? $0.id)\"" }
        return "This document has \(pages.count) pages (\(names.joined(separator: ", "))). Code generation "
            + "and the viewer cover only the first, \(names[0]); components on every page still resolve."
    }
}
