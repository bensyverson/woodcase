//
//  PagesCommand.swift
//  WoodcaseCommandCore
//

import ArgumentParser

/// `woodcase pages` — the document's pages.
///
/// A read verb by default and four act verbs beneath it, the shape `imports` has:
///
/// ```bash
/// woodcase pages design.pen                         # list
/// woodcase pages add design.pen Parts
/// woodcase pages rename design.pen Parts Library
/// woodcase pages mv design.pen Library --at 0
/// woodcase pages rm design.pen Library --move-components
/// ```
///
/// Moving a board to another page is `woodcase mv <file> <board> <page>`: a page is a
/// parent like any other. The cost of the default subcommand is that a `.pen` file named
/// literally `add`, `mv` or `rm` would be read as one; name it anything else, or write
/// `pages list ./add`.
struct Pages: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "pages",
        abstract: "Read and write: the pages of a .pen document.",
        discussion: """
        A page is named by its name or its id. Every verb that takes a parent takes a \
        page too, so a board moves to a page with `woodcase mv <file> <board> <page>`.
        """,
        subcommands: [PagesList.self, PagesAdd.self, PagesRename.self, PagesMove.self, PagesRemove.self],
        defaultSubcommand: PagesList.self
    )
}
