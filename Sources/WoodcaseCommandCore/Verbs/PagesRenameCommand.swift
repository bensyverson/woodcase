//
//  PagesRenameCommand.swift
//  WoodcaseCommandCore
//

import ArgumentParser
import Foundation
import Woodcase

/// `woodcase pages rename <file> <page> <name>` — rename a page.
struct PagesRename: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "rename",
        abstract: "Write: rename a page.",
        discussion: """
        The page's nodes and other keys stay. A name may repeat another page's but is \
        never blank. --rev guards the page.

          woodcase pages rename design.pen Parts Library --as ana
        """
    )

    @Argument(help: "The .pen file to edit.")
    var file: PenFilePath

    @Argument(help: "The page, by name or id.")
    var page: String

    @Argument(help: "Its new name.")
    var name: String

    @OptionGroup var revision: RevisionOption
    @OptionGroup var premise: GuardOption
    @OptionGroup var preview: DryRunOption
    @OptionGroup var identity: IdentityOptions<Identity.Attribution>
    @OptionGroup var output: OutputOptions

    func run() async throws {
        let url = try file.existingFile()
        let written = page
        let name = name
        let expected = revision.rev
        let pins = try premise.guards()
        let effect = preview.effect
        let writer = identity.identity
        let wantsJSON = output.json
        try await runReportingFailures(editing: url) {
            let target = try PageWrite.page(written)
            try await PageWrite.run(at: url, identity: writer, effect: effect, json: wantsJSON) { _ in
                .pageRename(BatchOperation.PageRenameOp(page: target, name: name, rev: expected, guards: pins))
            }
        }
    }
}
