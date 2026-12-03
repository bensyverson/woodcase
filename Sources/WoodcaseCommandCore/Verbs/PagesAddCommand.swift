//
//  PagesAddCommand.swift
//  WoodcaseCommandCore
//

import ArgumentParser
import Foundation
import Woodcase

/// `woodcase pages add <file> <name>` — add an empty page.
struct PagesAdd: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "add",
        abstract: "Write: add an empty page.",
        discussion: """
        The new page goes last, or at --at. Its id is new; a name may repeat another \
        page's but is never blank. --rev guards the whole document.

          woodcase pages add design.pen Parts --as ana
        """
    )

    @Argument(help: "The .pen file to edit.")
    var file: PenFilePath

    @Argument(help: "The new page's name.")
    var name: String

    @Option(name: .long, help: "Its position among the pages, counting from 0.")
    var at: Int?

    @OptionGroup var revision: RevisionOption
    @OptionGroup var premise: GuardOption
    @OptionGroup var preview: DryRunOption
    @OptionGroup var identity: IdentityOptions<Identity.Attribution>
    @OptionGroup var output: OutputOptions

    func run() async throws {
        let url = try file.existingFile()
        let name = name
        let at = at
        let expected = revision.rev
        let pins = try premise.guards()
        let effect = preview.effect
        let writer = identity.identity
        let wantsJSON = output.json
        try await runReportingFailures(editing: url) {
            try await PageWrite.run(at: url, identity: writer, effect: effect, json: wantsJSON) { _ in
                .pageAdd(BatchOperation.PageAddOp(name: name, at: at, rev: expected, guards: pins))
            }
        }
    }
}
