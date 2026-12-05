//
//  TreeCommand.swift
//  WoodcaseCommandCore
//

import ArgumentParser
import Foundation
import Woodcase

/// Prints the settled structure of a .pen file: one row per node.
///
/// This is the read verb to run first, and the cheap answer a screenshot is usually
/// standing in for. Every rect is computed by the layout engine after component
/// expansion and variable resolution, so a read taken straight after a write reports
/// what the file actually renders, never an authored size.
struct Tree: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Read: the settled node tree of a .pen file, one row per node.",
        discussion: """
        A read verb: it takes a shared lock, writes nothing, and leaves the file's \
        bytes and modification date alone.

        The header line carries the document's `docrev`, which changes under any write \
        anywhere in the file — to guard a write, quote a node's `rev` (`get`, or --json \
        here) with --rev, so a node that changed underneath fails loudly instead of \
        being edited blind. A second line names the columns. Each row is the \
        node's name indented by depth, its type, the settled rect as `x,y,w×h`, its \
        flags, any --props columns, and its id — always the last cell. A `*` before \
        the name marks a reusable component definition. Flags are `-` or joined by \
        commas: `+N` for children the listing left out, `3runs` for a text styled by \
        runs, a connection's ends, and `⚠partial` / `⚠clipped` for a node that leaves \
        its parent. A cell with a space is JSON-quoted and `-` is absent, so a row \
        splits on runs of spaces; a --props cell is the value as `set` takes it back.

        --json carries the header's docrev as "documentRevision" and a per-node `rev` on every row: a content hash of everything that \
        node renders — what the file stores under it, and, through each component \
        instance, the definition it draws — so one frame's rev pins its whole subtree. \
        That is the token to quote on --rev or --guard; the docrev \
        moves under any writer, a subtree's rev does not, and quoting the docrev earns \
        a hint when it is current and a refusal when it is not. Editing a component definition \
        moves the definition's rev and every instance's, because every instance now \
        draws something else.

        COORDINATES are parent-relative: a row's `x,y` is its offset inside its own \
        parent, and only a top-level node's rect is in canvas coordinates. --absolute \
        prints the same column in document space instead, from the same walk `shot \
        --outline` draws with, so two nodes in different parents can be compared \
        without adding up their ancestors. --json needs no flag: every row carries \
        `rect` and `absRect` both.

        --expand walks into component instances, listing each node under the id \
        path the expansion gives it, and that includes the children an instance \
        injects into a slot frame — a filled slot reads as filled. Those injected \
        ids name the nodes but are not yet addresses any verb resolves: change what \
        a slot holds by writing its `children` override again, whole.

        A file of several pages is listed page by page, each page's rows under a `page` \
        line; --page lists one. A node on a page past the first is addressed with its \
        page in front (Parts/Button), and a path naming no page means the first.

        The last column of a row is an address every other verb accepts. Property \
        paths are the same ones `set` writes, prefixed `common.` or `kind.`, and \
        --props takes a comma-separated list of them. Written bare, --props widens \
        the listing with the columns most files carry.

          woodcase tree design.pen Dashboard --depth 2 --props kind.fill

        """
    )

    @Argument(help: "The .pen file to read.")
    var file: PenFilePath

    @Argument(help: "The subtree to list — an id, a name path, or an instance path. Omit for the whole file.")
    var node: String?

    @OptionGroup var pageFilter: PageFilterOption

    @Option(name: .long, help: "How many levels below the root to descend. 0 lists the roots alone.")
    var depth: Int?

    @Option(
        name: .long,
        help: ArgumentHelp(
            "Property paths to show as columns, comma separated, e.g. \"kind.fills,common.name\". "
                + "Bare --props shows \(Tree.defaultPropertyPaths.joined(separator: ", "))."
        )
    )
    var props: String?

    @OptionGroup var themePin: ThemeOption

    @Flag(name: .long, help: "Walk into component instances, addressing their nodes by id path.")
    var expand: Bool = false

    @Flag(
        name: .long,
        help: ArgumentHelp(
            "Print rects in document space rather than relative to each node's parent. "
                + "--json carries both without it."
        )
    )
    var absolute: Bool = false

    @OptionGroup var output: OutputOptions

    @OptionGroup var reader: IdentityOptions<Identity.Reader>

    /// Reads the file and prints the outline, or the JSON report.
    func run() async throws {
        let url = try file.existingFile()
        let pins = try ThemePinParser.parse(themePin.theme)
        let properties = Tree.propertyPaths(in: props)
        if let depth, depth < 0 {
            throw ValidationError("--depth must be 0 or more; \(depth) descends nothing.")
        }

        try await runReportingFailures(editing: url) {
            let diagnostics = PenDiagnosticCollector()
            defer { StandardError.write(diagnostics) }
            let read = try await CommandTransaction.read(at: url, diagnostics: diagnostics, fonts: .shared) { document in
                do {
                    let page = try pageFilter.pageID(in: document)
                    let rows = try TreeView.rows(
                        of: document,
                        root: node,
                        page: page,
                        depth: depth,
                        expandInstances: expand,
                        theme: pins,
                        properties: properties
                    )
                    try PropertyColumnRefusal.refuseUndefinedPaths(properties, in: rows)
                    let text = try render(
                        rows, revision: document.documentRevision, properties: properties,
                        pages: TreeView.pageHeadings(of: document, root: node, page: page)
                    )
                    print(text)
                    PropertyColumnWarning.warnAboutEmptyColumns(properties, in: rows, expand: expand)
                    return (revision: document.documentRevision, nodes: rows.map(\.id))
                } catch {
                    throw CommandFailure.describing(error, in: document, editing: url)
                }
            }.value
            await ViewLogging.record(
                .tree, of: url, by: reader.identity, revision: read.revision, nodes: read.nodes
            )
        }
    }

    // MARK: - Output

    /// The bytes the verb prints: the JSON report, or the header line and the outline.
    ///
    /// - Parameters:
    ///   - rows: The rows to render.
    ///   - revision: The document's revision, for the header or the report.
    ///   - properties: The property columns that were asked for.
    /// - Returns: The whole of stdout, without a trailing newline.
    /// - Throws: Whatever the JSON encoder throws.
    private func render(
        _ rows: [TreeRow], revision: String, properties: [String], pages: [TreeReport.Page]
    ) throws -> String {
        guard !output.json else {
            return try TreeFormatter.json(rows, documentRevision: revision, pages: pages)
        }
        // The header says which coordinate system the rect column is in, because a
        // saved outline outlives the command line that produced it and the two forms
        // are indistinguishable on a top-level node.
        let header = "docrev \(revision)  \(rows.count) \(rows.count == 1 ? "row" : "rows")"
            + (absolute ? "  absolute" : "")
        let outline = TreeFormatter.text(rows, properties: properties, absolute: absolute, pages: pages)
        return outline.isEmpty ? header : "\(header)\n\(outline)"
    }

    /// The columns a bare `--props` widens the listing with.
    ///
    /// The four properties an authored file carries most of, once the columns a row
    /// already has — type, name, rect, id — are set aside: what shapes a container's
    /// children, what it is painted with, what it says, and how big the words are.
    /// Counted over the mobile-viewer kit with
    /// `python3 -c` over its 307 nodes (`project/2026-08-31-mobile-viewer/mobile-viewer.pen`):
    /// fill 163, layout 98, content 74, fontSize 74.
    static let defaultPropertyPaths = ["kind.layout", "kind.fills", "kind.content", "kind.fontSize"]

    /// Splits a `--props` value into property paths.
    ///
    /// A flag written but left empty — `--props`, filled in by ``BareOptionValue``, or
    /// `--props=` — names no columns in particular, so it gets ``defaultPropertyPaths``.
    /// Every other read defaults sensibly, and a flag whose only answer to being written
    /// bare is `Missing value for '--props <props>'` teaches nothing.
    ///
    /// - Parameter value: The flag's value, or `nil` when it was not given.
    /// - Returns: The paths, trimmed, in the order written, with empties dropped; the
    ///   defaults for an empty value, and none at all when the flag was absent.
    static func propertyPaths(in value: String?) -> [String] {
        guard let value else { return [] }
        let paths = value
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        return paths.isEmpty ? defaultPropertyPaths : paths
    }
}
