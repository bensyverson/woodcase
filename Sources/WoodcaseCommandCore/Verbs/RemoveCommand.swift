//
//  RemoveCommand.swift
//  WoodcaseCommandCore
//

import ArgumentParser
import Foundation
import Woodcase

/// Deletes a node and everything under it.
struct RemoveCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "rm",
        abstract: "Write: delete a node and its descendants.",
        discussion: """
        An act verb, and the one whose consequence can exceed its target. Deleting a \
        reusable component, or a board holding one, while instances of it survive \
        elsewhere is refused, listing the instances by path — they would silently \
        become plain frames. Two flags answer it: --detach turns every such instance \
        into a real copy of what it showed, then deletes; --move-components first \
        moves the components still used to the top level of the first page (with any \
        they use), then deletes the rest. A board that is itself such a component is \
        moved there instead of deleted.

        The connectors that end on the node, or on anything inside it, go with it in \
        the same edit, so none is left pointing at nothing; one undo brings both back.

        The answer names what went, the connectors included, and the document's new \
        revision. There is no node revision to report, because there is no longer a node.

        \(AddressArgument.addressForms)

        EXAMPLE
          woodcase rm design.pen Library/Button --detach --as ana
        """
    )

    @Argument(help: "The .pen file to edit.")
    var file: PenFilePath

    @Argument(help: "The node to delete.")
    var node: String

    @OptionGroup var components: ComponentChoiceOptions

    @OptionGroup var revision: RevisionOption
    @OptionGroup var premise: GuardOption
    @OptionGroup var preview: DryRunOption
    @OptionGroup var identity: IdentityOptions<Identity.Attribution>
    @OptionGroup var output: OutputOptions

    func run() async throws {
        let url = try file.existingFile()
        let target = try AddressArgument.node(node)
        let choice = components.choice
        let expected = revision.rev
        let pins = try premise.guards()
        let effect = preview.effect
        let writer = identity.identity
        let wantsJSON = output.json

        try await runReportingFailures(editing: url) {
            let outcome = try await CommandTransaction.run(at: url, identity: writer, effect: effect, fonts: .shared) { document, recorder in
                do {
                    let findings = try effect.preview(of: document)
                    // The path has to be read before the delete: afterwards there is no
                    // node to name, and `#id` is not what the caller typed.
                    let id = try document.resolve(target).targetID
                    let path = document.namePath(of: id)
                    let result = try BatchApplier.applyOne(
                        .rm(BatchOperation.RemoveOp(
                            target: target, components: choice, rev: expected, guards: pins
                        )),
                        to: document,
                        recorder: recorder,
                        log: ActivityLogLocation.log(for: url),
                        file: url
                    )
                    RevisionHintNote.say(result.revisionHints, file: url)
                    return try WriteReport(
                        path: path,
                        id: id,
                        documentRevision: document.documentRevision,
                        divergences: result.divergences,
                        dryRun: effect == .dryRun,
                        lint: findings?.introduced(in: document) ?? []
                    ).rendered(json: wantsJSON)
                } catch {
                    throw CommandFailure.describing(error, in: document, editing: url)
                }
            }
            OutsideWriteNote.report(outcome, json: wantsJSON)
            print(outcome.value)
        }
    }
}
