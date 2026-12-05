//
//  GetCommand.swift
//  WoodcaseCommandCore
//

import ArgumentParser
import Foundation
import Woodcase

/// Prints one node as `.pen` JSON, with the revision a write must quote back.
///
/// `woodcase tree` says what is there; this says what one node *is*. The JSON is the
/// file's own canonical form, so it diffs against the file it came from and can be
/// pasted back into one.
struct Get: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Read: one node of a .pen file as canonical .pen JSON, with its rev and the docrev.",
        discussion: """
        A read verb: it takes a shared lock, writes nothing, and leaves the file's \
        bytes and modification date alone.

        The first three lines are the ones a write answers with: the node's name path \
        (JSON-quoted when it holds a space) and its id-form address, then `rev` (the \
        node's rev — quote that back with --rev on the write that follows) and \
        `docrev` (the document's, which moves under any write in the file). The JSON is \
        the node as the file stores it, without its children: `woodcase tree` is the \
        structural read.

        --json wraps the same answer as one object instead: the node under "node", \
        beside "nodeRevision" and "documentRevision" — "props" when the node publishes parameters, and "properties" \
        when it sets a Woodcase-owned value (kind.strokeDash, common.locked, …), by the \
        path `set` writes; the JSON keeps those in metadata.woodcase, and the outline \
        lists them in a "woodcase-owned" block above it. That is \
        the NodeReport doc.get returns in `woodcase js`.

        --expand prints the node as it renders instead, children and all: a component \
        instance appears with the component's subtree under it, overrides applied, \
        every id prefixed by the instance's own. Those descendant ids \
        (`Nav01/Bdg01/Cnt01`) are addresses every other verb accepts; the instance's \
        own root is an expansion artifact (`Nav01/Btn01`) and is still addressed as \
        the ref, which is what the header lines print. An address that points \
        *inside* an instance is always answered this way, because it names no stored \
        node; its rev is the instance's, since that is where an override to it \
        is written. Variables are left as written — `woodcase tree --props` reports \
        resolved values.

        --instances asks the opposite question of a reusable component: which `ref` \
        nodes draw it. Under the same three header lines and a count, one row per \
        instance in document order — its own rev, how it is placed, its address \
        and its id, under a header row — so an agent about to override \
        one already holds the pin that write needs. An instance written inside a slot \
        fill, or as an override replacing a node or repointing a nested ref, has no id \
        of its own: its row names it by expanded address (`Card1/Btn2`), carries the \
        rev of the ref whose override writes it, and is placed `fill`, \
        `replacement` or `repoint` rather than `stored` — a `set` on it is an override \
        on that ref. These are the instances `rm` counts too. It prints no \
        node, so it does not combine with --expand, and a node that is not reusable is \
        refused rather than answered with an empty list.

          woodcase get design.pen Dashboard/Header/Title --json
          woodcase get design.pen Button --instances

        """
    )

    @Argument(help: "The .pen file to read.")
    var file: PenFilePath

    @Argument(help: "The node — an id, a name path, or an instance path.")
    var node: String

    @Flag(name: .long, help: "Print the node as it renders: instances expanded, overrides applied.")
    var expand: Bool = false

    @Flag(name: .long, help: "List every instance of this reusable component instead of the node.")
    var instances: Bool = false

    @OptionGroup var output: OutputOptions

    @OptionGroup var reader: IdentityOptions<Identity.Reader>

    /// Reads the file and prints the node, or its instances.
    func run() async throws {
        let url = try file.existingFile()
        guard !(instances && expand) else {
            throw CommandFailure(
                message: "--instances lists the refs that draw a component and prints no node, so "
                    + "--expand has nothing to expand. Run one or the other.",
                exitCode: .usage
            )
        }

        try await runReportingFailures(editing: url) {
            let diagnostics = PenDiagnosticCollector()
            defer { StandardError.write(diagnostics) }
            let read = try await CommandTransaction.read(at: url, diagnostics: diagnostics, fonts: .shared) { document in
                do {
                    let rendered: String
                    let nodes: [String]
                    if instances {
                        let report = try InstanceLookup.find(node, in: document)
                        rendered = try text(forInstances: report)
                        nodes = [report.definition.id] + report.instances.map(\.id)
                    } else {
                        let found = try NodeLookup.find(node, in: document, expanding: expand)
                        rendered = try text(for: found)
                        nodes = [found.address]
                    }
                    print(rendered)
                    return (revision: document.documentRevision, nodes: nodes)
                } catch {
                    throw CommandFailure.describing(error, in: document, editing: url)
                }
            }.value
            // A plain get prints the node without its children; --expand prints them.
            await ViewLogging.record(
                .get, of: url, by: reader.identity, revision: read.revision, nodes: read.nodes,
                scope: expand ? .subtrees : .nodes
            )
        }
    }

    // MARK: - Output

    /// The bytes the verb prints: the wrapped report, or the two header lines and the node.
    ///
    /// - Parameter found: The node and its revision.
    /// - Returns: The whole of stdout, without a trailing newline.
    /// - Throws: Whatever the JSON encoder throws.
    private func text(for found: NodeLookup.Result) throws -> String {
        guard !output.json else {
            return try CanonicalJSON.text(found.report)
        }
        let header = "\(RowCell.text(found.path))  \(found.address)\nrev  \(found.nodeRevision)\ndocrev  \(found.documentRevision)"
        let json = try CanonicalJSON.text(found.node)
        let props = ParameterListFormatter.text(found.parameters)
        let natural = NaturalPathListFormatter.text(found.report.properties)
        return [header, props, natural, json].compactMap(\.self).joined(separator: "\n")
    }

    /// The bytes `--instances` prints: the definition's header lines and one row per
    /// `ref` that draws it.
    ///
    /// - Parameter report: The definition and its instances, from ``InstanceLookup``.
    /// - Returns: The whole of stdout, without a trailing newline.
    /// - Throws: Whatever the JSON encoder throws.
    private func text(forInstances report: InstanceReport) throws -> String {
        try output.json
            ? InstanceReportFormatter.json(report)
            : InstanceReportFormatter.text(report)
    }
}
