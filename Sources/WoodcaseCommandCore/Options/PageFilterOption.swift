//
//  PageFilterOption.swift
//  WoodcaseCommandCore
//

import ArgumentParser
import Woodcase

/// The `--page` filter of a read verb: one page of a file, by name or id.
struct PageFilterOption: ParsableArguments {
    @Option(name: .long, help: "Read one page alone, named by its name or id. Omit to read every page.")
    var page: String?

    /// The id of the page asked for.
    ///
    /// - Parameter document: The document being read.
    /// - Returns: The page's id, or `nil` when no page was asked for.
    /// - Throws: ``EditingError/pageNotNamed(address:pages:)`` or
    ///   ``EditingError/ambiguousPage(address:candidates:)``.
    func pageID(in document: EditableDocument) throws -> String? {
        try page.map { try document.resolvePage($0) }
    }
}
