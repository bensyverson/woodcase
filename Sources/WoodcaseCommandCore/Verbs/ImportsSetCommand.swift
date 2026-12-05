//
//  ImportsSetCommand.swift
//  WoodcaseCommandCore
//

import ArgumentParser
import Foundation
import Woodcase

/// `woodcase imports set <file> <alias> <path>` — add an import or repoint one.
///
/// ```bash
/// woodcase imports set design.pen V ./library.pen
/// woodcase imports set design.pen V ./library-v2.pen
/// ```
///
/// An alias the document already has has its path changed; one it does not have is
/// added — the same add-or-change `vars set` makes, and the same one the batch line
/// `{"op":"import","alias":…,"path":…}` makes.
///
/// Repointing an alias is the one write here whose consequence can exceed its target,
/// and it is not refused: every `V:`-prefixed identifier now resolves against a
/// different file, so a component the old library defined and the new one does not
/// stops resolving. `--dry-run` rehearses it and prints the findings that would follow.
///
/// A path to a local file that is not there is refused, with the near file in the same
/// folder: every identifier under the alias would stop resolving at exit 0, which is a
/// typo reading as success. Pointing at a library that does not exist *yet* is
/// legitimate, and `--allow-missing` says so.
struct ImportsSet: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "set",
        abstract: "Write: add a library import, or change the path an alias points at.",
        discussion: """
        The alias is the prefix every identifier the library defines takes — a component \
        `Bt0aA` in the library imported as V is addressed `V:Bt0aA` — so changing an \
        alias's path repoints every one of them at once. Rehearse it with --dry-run, \
        which prints the findings the change would introduce and writes nothing.

        A path is relative to the document's folder. A local file that is not there is \
        refused, naming the near file beside it; --allow-missing stores the path anyway, \
        for a library you are about to create. A URL is stored without a check.

          woodcase imports set design.pen V ./library.pen --as ana
        """
    )

    /// What one `set` did.
    struct Report: Friendly {
        /// Creates a report.
        ///
        /// - Parameters:
        ///   - importRow: The import as it now stands.
        ///   - revision: The document revision the write left behind.
        ///   - dryRun: Whether this was a rehearsal. A rehearsal drops the revision —
        ///     the file is still at the one it had — and gains the marker and the
        ///     findings. See ``DryRunOption``.
        ///   - lint: The findings the write would introduce, from
        ///     ``Woodcase/LintPreview``. Only a dry run has any.
        init(
            importRow: ImportFormatter.Row,
            documentRevision: String,
            dryRun: Bool = false,
            lint: [LintFinding] = []
        ) {
            self.importRow = importRow
            self.documentRevision = dryRun ? nil : documentRevision
            self.dryRun = dryRun ? true : nil
            self.lint = dryRun ? lint : nil
        }

        /// The import as it now stands.
        let importRow: ImportFormatter.Row

        /// The document revision the write left behind, or `nil` for a dry run — which
        /// made none, and leaves the file at the one it already had.
        let documentRevision: String?

        /// `true` when nothing was written, `nil` when something was.
        let dryRun: Bool?

        /// The lint findings the write would introduce, or `nil` for a real write.
        let lint: [LintFinding]?

        /// The rows a `set` answers with: the import, then the revision.
        ///
        /// A dry run leads with ``DryRunOption/marker``, prints no revision — it made
        /// none — and follows with the findings it would introduce.
        var text: String {
            var lines: [String] = dryRun == true ? [DryRunOption.marker] : []
            lines += ImportFormatter.lines(for: [importRow])
            if let documentRevision {
                lines.append("docrev  \(documentRevision)")
            }
            if let lint, !lint.isEmpty {
                lines.append(LintFormatter.text(lint))
            }
            return lines.joined(separator: "\n")
        }

        /// `import` on the wire: the Swift name only avoids the keyword.
        private enum CodingKeys: String, CodingKey {
            case importRow = "import"
            case documentRevision, dryRun, lint
        }
    }

    @Argument(help: "The .pen file to edit.")
    var file: PenFilePath

    @Argument(help: "The alias every identifier the library defines is prefixed with.")
    var alias: String

    @Argument(help: "The file path or URL the alias resolves to.")
    var path: String

    @Flag(name: .long, help: "Store the path even though no file is there yet.")
    var allowMissing: Bool = false

    @OptionGroup var preview: DryRunOption
    @OptionGroup var identity: IdentityOptions<Identity.Attribution>
    @OptionGroup var output: OutputOptions

    /// Writes the import and prints what it made.
    func run() async throws {
        let url = try file.existingFile()
        let alias = alias
        let path = path
        let allowMissing = allowMissing
        let effect = preview.effect
        try await runReportingFailures(editing: url) {
            let outcome = try await CommandTransaction.run(
                at: url, identity: identity.identity, effect: effect,
                fonts: .shared
            ) {
                document, recorder in
                // Inside the transaction, so a file this build may not write is refused
                // for that first, as every write verb refuses it.
                if !allowMissing {
                    try Self.refuseMissing(path, importedBy: url)
                }
                do {
                    return try Self.apply(
                        alias: alias, path: path, to: document, through: recorder, effect: effect
                    )
                } catch {
                    throw CommandFailure.describing(error, in: document, editing: url)
                }
            }
            let report = outcome.value
            OutsideWriteNote.report(outcome, json: output.json)
            if output.json {
                try print(ImportFormatter.json(report))
            } else {
                print(report.text)
            }
        }
    }

    // MARK: - Private

    /// Refuses an import path that names a local file that is not there.
    ///
    /// - Parameters:
    ///   - path: The import path as typed.
    ///   - document: The importing document's file.
    /// - Throws: ``CommandFailure`` with ``ExitCode/usage``, leading with the near file
    ///   in the same folder when there is one.
    private static func refuseMissing(_ path: String, importedBy document: URL) throws {
        guard let missing = PenLibraries.missingFile(at: path, relativeTo: document) else { return }
        let near = PenLibraries.nearPaths(to: path, missing: missing)
        let statement = "\(path) is not there: no file at \(missing.path)"
        let lead = near.isEmpty
            ? "\(statement)."
            : "\(statement); did you mean \(near.map { "`\($0)`" }.joined(separator: " or "))?"
        throw CommandFailure(
            message: "\(lead) Nothing was written. A path is relative to the document's folder; "
                + "pass --allow-missing to store it for a library you have not created yet.",
            exitCode: .usage
        )
    }

    /// Adds the import, or changes the path of the alias the document already has.
    ///
    /// - Parameters:
    ///   - alias: The namespace prefix.
    ///   - path: The file path or URL it resolves to.
    ///   - document: The document being edited.
    ///   - recorder: The recorder the write goes through, so the activity log gets an
    ///     `import` event.
    ///   - effect: Whether this is a rehearsal, which is what decides whether the
    ///     findings are collected and the revision dropped.
    /// - Returns: What the write made.
    /// - Throws: Whatever the operation itself throws.
    private static func apply(
        alias: String,
        path: String,
        to document: EditableDocument,
        through recorder: ActivityRecorder,
        effect: WriteEffect
    ) throws -> Report {
        let findings = try effect.preview(of: document)
        if document.imports?[alias] == nil {
            try recorder.apply(.addImport(EditOperation.AddImport(alias: alias, path: path)))
        } else {
            try recorder.apply(.updateImport(EditOperation.UpdateImport(alias: alias, path: path)))
        }
        return try Report(
            importRow: ImportFormatter.row(for: alias, path: path, in: document),
            documentRevision: document.documentRevision,
            dryRun: effect == .dryRun,
            lint: findings?.introduced(in: document) ?? []
        )
    }
}
