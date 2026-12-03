//
//  PagesMoveCommand.swift
//  WoodcaseCommandCore
//

import ArgumentParser
import Foundation
import Woodcase

/// `woodcase pages mv <file> <page> --at <n>` — reorder the pages.
struct PagesMove: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "mv",
        abstract: "Write: move a page among the pages.",
        discussion: """
        --at is the page's final position, counting from 0. The first page is the one a \
        path that names no page means. --rev guards the page. To move a board to a \
        page, use `woodcase mv <file> <board> <page>`.

          woodcase pages mv design.pen Library --at 0 --as ana
        """
    )

    @Argument(help: "The .pen file to edit.")
    var file: PenFilePath

    @Argument(help: "The page, by name or id.")
    var page: String

    @Option(name: .long, help: "Its final position among the pages, counting from 0.")
    var at: Int

    @OptionGroup var revision: RevisionOption
    @OptionGroup var premise: GuardOption
    @OptionGroup var preview: DryRunOption
    @OptionGroup var identity: IdentityOptions<Identity.Attribution>
    @OptionGroup var output: OutputOptions

    func run() async throws {
        let url = try file.existingFile()
        let written = page
        let at = at
        let expected = revision.rev
        let pins = try premise.guards()
        let effect = preview.effect
        let writer = identity.identity
        let wantsJSON = output.json
        try await runReportingFailures(editing: url) {
            let target = try PageWrite.page(written)
            try await PageWrite.run(at: url, identity: writer, effect: effect, json: wantsJSON) { _ in
                .pageMv(BatchOperation.PageMoveOp(page: target, at: at, rev: expected, guards: pins))
            }
        }
    }
}
