import ArgumentParser
import CoreGraphics
import Foundation
import Woodcase

/// Renders a whole .pen file to PNG or PDF, one output per theme combination.
struct Render: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Render: a whole .pen file to PNG or PDF.",
        discussion: """
        A render verb: it reads the file, settles the layout and writes an image \
        beside it — one per theme combination when the document defines theme axes, \
        named for the pins it rendered under. Every page's boards are drawn; in a file of \
        several pages each PNG names its page too. `woodcase shot` is the cheaper sibling, \
        scoped to one node. The libraries the file's own `imports` name are read \
        from beside it; a missing one is a warning, and fails --strict.

          woodcase render design.pen --format pdf --theme "mode=dark" --output-dir out
        """
    )

    @Argument(help: "The .pen file to render.")
    var input: PenFilePath

    @Option(name: .long, help: "Output format: png or pdf.")
    var format: OutputFormat = .png

    @Option(name: .long, help: "Scale factor for PNG output.")
    var scale: Int = 2

    @OptionGroup var themePin: ThemeOption

    @Option(name: .long, help: "JSON dictionary of variable overrides.")
    var vars: String?

    @Option(name: .long, help: "Path to a JSON file of variable overrides.")
    var varsFile: String?

    @Option(name: .long, help: "Output directory (defaults to input file's directory).")
    var outputDir: String?

    @Flag(name: .long, help: "Fail on warnings (missing fonts, broken refs, etc.); notices never fail.")
    var strict: Bool = false

    @OptionGroup var reader: IdentityOptions<Identity.Reader>

    /// Reads the file, settles each theme combination's layout and writes the images.
    ///
    /// The pipeline itself — resolve, prepare fonts and images, lay out, draw — is the
    /// library's ``Woodcase/PenBoardRenderer``; this verb chooses the combinations, names
    /// the files and reports.
    ///
    /// - Throws: ``CommandFailure`` when the .pen file cannot be read, and whatever
    ///   the parser, the layout engine or the exporters throw.
    func run() async throws {
        let inputURL = try input.existingFile()
        // Named after the document and written beside it — beside a bundle, not inside.
        let location = PenLocation(inputURL)
        let baseName = location.name
        let outputDirectory = outputDir.map { URL(fileURLWithPath: $0) }
            ?? location.containingDirectory
        let diagnostics = PenDiagnosticCollector()

        // Read the file and the libraries it imports. Each combination is expanded for the
        // canvas as it is drawn — keeping reusable definitions: a definition placed in
        // visible flow is an artboard like any other, exactly as it is for `shot`, `tree`
        // and the viewer — so one expanded document is alive at a time, not one per
        // combination.
        let pins = try ThemePinParser.parse(themePin.theme)
        let read = try await CommandTransaction.read(
            at: inputURL, diagnostics: diagnostics, fonts: .shared
        ) { editable in
            editable.readContext.libraries.report(into: diagnostics)
            return (
                combinations: PenBoardSource.Combinations(of: editable, documentURL: inputURL, pins: pins),
                revision: editable.documentRevision
            )
        }.value
        let combinations = read.combinations
        let variableOverrides = try parseVariableOverrides()
        let useSubdirectories = combinations.themes.count > 1
        // Decided once for the document, not per combination: an artboard keeps the
        // same file name in every theme's subdirectory, even in a combination where
        // it happens to be the only one that matches. Read, with the shaders, from the
        // document under the default theme, dropped before the first combination draws.
        let isMultiFrame: Bool
        do {
            let document = combinations.source(under: [:]).document
            // Once per document, not per theme combination: the same shaders go undrawn in each.
            if let shaders = ShaderFills.diagnostic(under: document.allPageChildren) {
                diagnostics.add(shaders)
            }
            isMultiFrame = document.allPageChildren.count { node in
                if case .frame = node.kind {
                    return true
                }
                return false
            } > 1
        }

        var totalFiles = 0
        var drawn: [String] = []
        for combo in combinations.themes {
            let source = await combinations.source(under: combo) { expanded in
                let resolved = PenVariableResolver.resolve(
                    expanded, theme: combo, overrides: variableOverrides
                )
                await GoogleFontResolver.shared.prepareFonts(
                    for: resolved, relativeTo: inputURL, diagnostics: diagnostics
                )
            }
            let scene = await PenBoardRenderer.prepare(
                source, boards: .all,
                options: PenBoardRenderOptions(
                    theme: combo, variableOverrides: variableOverrides, fonts: .shared, images: .shared
                ),
                diagnostics: diagnostics
            )
            guard !scene.boards.isEmpty else { continue }

            let comboDir: URL = if useSubdirectories, let subdir = ThemeCombination.subdirectoryName(for: combo) {
                outputDirectory.appendingPathComponent(subdir)
            } else {
                outputDirectory
            }

            totalFiles += format == .pdf ? 1 : scene.boards.count
            drawn += scene.boards.map(\.id).filter { !drawn.contains($0) }
            let themeValues: [String] = useSubdirectories
                ? combo.sorted(by: { $0.key < $1.key }).map(\.value)
                : []

            switch format {
            case .png:
                let filenames = Self.pngFilenames(
                    for: scene.boards, of: source.document, baseName: baseName, scale: scale,
                    isMultiFrame: isMultiFrame, activeThemeValues: themeValues
                )
                for (board, filename) in zip(scene.boards, filenames) {
                    guard let image = scene.image(of: board, scale: CGFloat(scale)) else {
                        throw RenderError.renderFailed(board.name ?? board.id)
                    }
                    try ImageExporter.writePNG(image, to: comboDir.appendingPathComponent(filename))
                }
            case .pdf:
                let filename = OutputNamer.filename(
                    baseName: baseName, frameName: nil, format: .pdf,
                    scale: scale, isMultiFrame: isMultiFrame
                )
                try PDFExporter.writePDF(pages: scene.pdfPages(), to: comboDir.appendingPathComponent(filename))
            }
        }

        // Report diagnostics
        if diagnostics.hasIssues {
            for diagnostic in diagnostics.diagnostics {
                FileHandle.standardError.write(
                    Data("\(diagnostic)\n".utf8)
                )
            }
            // A notice — a file from a newer Pen — is something to read, not a failure.
            if strict, diagnostics.contains(atLeast: .warning) {
                throw ExitCode.failure
            }
        }

        print("Rendered \(totalFiles) file(s) to \(outputDirectory.path)")
        await ViewLogging.record(
            .render, of: inputURL, by: reader.identity, revision: read.revision, nodes: drawn, scope: .subtrees
        )
    }

    // MARK: - Output Names

    /// The PNG filename of each board of one theme combination: a document of one page
    /// names a board by itself (``OutputNamer/filename(baseName:frameName:format:scale:isMultiFrame:activeThemeValues:)``),
    /// one of several pages by its page too, so no two boards share a file
    /// (``OutputNamer/pagedFilenames(baseName:boards:scale:activeThemeValues:)``).
    private static func pngFilenames(
        for boards: [PenBoardScene.Board], of document: PenDocument, baseName: String, scale: Int,
        isMultiFrame: Bool, activeThemeValues: [String]
    ) -> [String] {
        guard document.pages.count > 1 else {
            return boards.map { board in
                OutputNamer.filename(
                    baseName: baseName, frameName: board.name, format: .png, scale: scale,
                    isMultiFrame: isMultiFrame, activeThemeValues: activeThemeValues
                )
            }
        }
        let named = boards.map { board in
            let page = document.pages.first { $0.children.contains { $0.id == board.id } }
            let name = page?.name?.trimmingCharacters(in: .whitespaces) ?? ""
            return OutputNamer.PagedBoard(page: name.isEmpty ? page?.id ?? "" : name, name: board.name, id: board.id)
        }
        return OutputNamer.pagedFilenames(
            baseName: baseName, boards: named, scale: scale, activeThemeValues: activeThemeValues
        )
    }

    // MARK: - Variable Overrides

    private func parseVariableOverrides() throws -> [String: AnyCodable] {
        var overrides: [String: AnyCodable] = [:]

        if let varsFile {
            let url = URL(fileURLWithPath: varsFile)
            let data = try Data(contentsOf: url)
            let dict = try JSONDecoder().decode([String: AnyCodable].self, from: data)
            overrides.merge(dict) { _, new in new }
        }

        if let vars {
            guard let data = vars.data(using: .utf8) else {
                throw ValidationError("Invalid --vars JSON string.")
            }
            let dict = try JSONDecoder().decode([String: AnyCodable].self, from: data)
            overrides.merge(dict) { _, new in new }
        }

        return overrides
    }

    /// A frame the pipeline could not draw; `shot` throws it too.
    enum RenderError: Error, CustomStringConvertible {
        /// CoreGraphics would not make the frame's bitmap.
        case renderFailed(String)

        var description: String {
            switch self {
            case let .renderFailed(name):
                "Failed to render frame '\(name)'"
            }
        }
    }
}
