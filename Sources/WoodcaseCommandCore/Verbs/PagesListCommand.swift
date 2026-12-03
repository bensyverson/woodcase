//
//  PagesListCommand.swift
//  WoodcaseCommandCore
//

import ArgumentParser
import Foundation
import Woodcase

/// `woodcase pages <file>` — a read verb listing the document's pages in order.
///
/// ```bash
/// woodcase pages design.pen
/// woodcase pages design.pen --json
/// ```
struct PagesList: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "list",
        abstract: "Read: the pages of a .pen file, first page first.",
        discussion: """
        A read verb: it takes a shared lock and writes nothing. Each row is the page's \
        name, its id and how many boards it holds; the first is the page a path that \
        names none means.

          woodcase pages list design.pen --json
        """
    )

    @Argument(help: "The .pen file to read.")
    var file: PenFilePath

    @OptionGroup var output: OutputOptions

    func run() async throws {
        let url = try file.existingFile()
        try await runReportingFailures(editing: url) {
            let listing = try await CommandTransaction.read(at: url, fonts: .shared) { document in
                PageListing(of: document)
            }.value
            try print(output.json ? Self.json(listing) : listing.text)
        }
    }

    /// The `--json` form of the listing.
    private static func json(_ listing: PageListing) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]
        return try String(decoding: encoder.encode(listing), as: UTF8.self)
    }
}
