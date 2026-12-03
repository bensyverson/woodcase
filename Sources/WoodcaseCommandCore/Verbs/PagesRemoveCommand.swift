//
//  PagesRemoveCommand.swift
//  WoodcaseCommandCore
//

import ArgumentParser
import Foundation
import Woodcase

/// `woodcase pages rm <file> <page>` — delete a page and every board on it.
struct PagesRemove: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "rm",
        abstract: "Write: delete a page and every board on it.",
        discussion: """
        Refused while a component on the page is used on another one, listing the \
        instances; --detach turns each into a standalone copy, and --move-components \
        moves the components still used to the top level of the first page left. The \
        only page cannot be deleted, nor one holding a locked node. One undo puts the \
        page back. --rev guards the page.

          woodcase pages rm design.pen Parts --move-components --as ana
        """
    )

    @Argument(help: "The .pen file to edit.")
    var file: PenFilePath

    @Argument(help: "The page, by name or id.")
    var page: String

    @OptionGroup var components: ComponentChoiceOptions
    @OptionGroup var revision: RevisionOption
    @OptionGroup var premise: GuardOption
    @OptionGroup var preview: DryRunOption
    @OptionGroup var identity: IdentityOptions<Identity.Attribution>
    @OptionGroup var output: OutputOptions

    func run() async throws {
        let url = try file.existingFile()
        let written = page
        let choice = components.choice
        let expected = revision.rev
        let pins = try premise.guards()
        let effect = preview.effect
        let writer = identity.identity
        let wantsJSON = output.json
        try await runReportingFailures(editing: url) {
            let target = try PageWrite.page(written)
            try await PageWrite.run(at: url, identity: writer, effect: effect, json: wantsJSON) { _ in
                .pageRm(BatchOperation.PageRemoveOp(page: target, components: choice, rev: expected, guards: pins))
            }
        }
    }
}
