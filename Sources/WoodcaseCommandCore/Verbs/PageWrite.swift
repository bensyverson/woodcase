//
//  PageWrite.swift
//  WoodcaseCommandCore
//

import Foundation
import Woodcase

/// The one way every `woodcase pages` act verb writes: its batch line, applied in a
/// transaction, answered with the page it wrote.
enum PageWrite {
    /// Applies one page line and returns the report to print.
    ///
    /// - Parameters:
    ///   - operation: Makes the line, given the document it will run against.
    ///   - url: The .pen file.
    ///   - identity: The writer.
    ///   - effect: Whether to keep the result.
    ///   - wantsJSON: Whether `--json` was passed.
    static func run(
        at url: URL,
        identity: String?,
        effect: WriteEffect,
        json wantsJSON: Bool,
        _ operation: @escaping @Sendable (EditableDocument) throws -> BatchOperation
    ) async throws {
        let outcome = try await CommandTransaction.run(at: url, identity: identity, effect: effect, fonts: .shared) { document, recorder in
            do {
                let findings = try effect.preview(of: document)
                let line = try operation(document)
                // The name is read before the write: a deleted page has none after it.
                let before = try line.targetAddress.map { try document.resolvePage($0.description) }
                let named = before.flatMap { document.page(id: $0)?.name }
                let result = try BatchApplier.applyOne(
                    line, to: document, recorder: recorder,
                    log: ActivityLogLocation.log(for: url), file: url
                )
                RevisionHintNote.say(result.revisionHints, file: url)
                let id = before ?? result.id
                let page = id.flatMap(document.page(id:))
                return try WriteReport(
                    path: page?.name ?? named,
                    id: id,
                    nodeRevision: id.flatMap { document.revision(of: $0) },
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

    /// A page argument as a batch line names it.
    ///
    /// - Parameter written: The argument.
    /// - Throws: ``EditingError/pageNotNamed(address:pages:)`` for one that is no address.
    static func page(_ written: String) throws -> NodeAddress {
        guard let address = NodeAddress(written) else {
            throw EditingError.pageNotNamed(address: written, pages: [])
        }
        return address
    }
}
