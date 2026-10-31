//
//  RenderOutputDigestTests.swift
//  WoodcaseCommandTests
//

import CryptoKit
import Foundation
import Testing
@testable import WoodcaseCommandCore

/// Holds `woodcase render`'s output to the bytes it wrote before its pipeline moved into
/// the library (``Woodcase/PenBoardRenderer``, leaf NNocVP): every file a run writes, by
/// name and SHA-256 (a PDF's per-run date and identifier stamps blanked first), for PNG
/// and PDF, theme subdirectories, a pinned theme, a reusable
/// definition in visible flow, connections, text and missing local images.
///
/// The digests were recorded against the CLI's own pipeline, before the move, so this is
/// a guard on the move and on any later change to the CLI's output: a change that alters
/// a rendered byte fails here. A deliberate change to the renderer regenerates them with
/// `UPDATE_GOLDEN=1 swift test --filter RenderOutputDigestTests` — read the diff of the
/// manifest, which names every file that changed. Every fixture names no `fontFamily`,
/// so text draws in the system's SF Pro and no run downloads a font; a different macOS
/// can still draw a glyph differently, which is a regeneration, not a regression.
@Suite("Render output digests")
struct RenderOutputDigestTests {
    /// One `woodcase render` run.
    struct Case: CustomTestStringConvertible {
        /// The fixture inside `Tests/WoodcaseTests/Fixtures`.
        let fixture: String
        /// The flags after the file, `--output-dir` aside.
        let flags: [String]

        /// The manifest key prefix: the fixture and its flags.
        var key: String {
            ([fixture] + flags).joined(separator: " ")
        }

        var testDescription: String {
            key
        }
    }

    /// The runs, each in PNG and PDF.
    static let cases: [Case] = [
        "render-theme-axis.pen", "render-theme-unthemed-only.pen", "render-reusable-visible.pen",
        "connectors-routes.pen", "render-clipping-and-gradients.pen", "render-image-crops.pen", "batch.pen",
    ].flatMap { fixture in
        [Case(fixture: fixture, flags: []), Case(fixture: fixture, flags: ["--format", "pdf"])]
    } + [
        Case(fixture: "render-theme-axis.pen", flags: ["--theme", "mode=dark"]),
        Case(fixture: "batch.pen", flags: ["--scale", "1"]),
        Case(fixture: "batch.pen", flags: ["--scale", "3"]),
    ]

    /// The recorded digests: `<case key> | <path under the output directory>` to SHA-256.
    static let manifestURL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("Fixtures/render-output-digests.json")

    @Test("render writes the recorded bytes", arguments: cases)
    func renderWritesTheRecordedBytes(_ testCase: Case) throws {
        let digests = try Self.render(testCase)
        let update = ProcessInfo.processInfo.environment["UPDATE_GOLDEN"] == "1"
        if update {
            try Self.record(digests, for: testCase)
            return
        }
        let manifest = try Self.manifest()
        let recorded = manifest.filter { $0.key.hasPrefix(testCase.key + " | ") }
        #expect(!recorded.isEmpty, "no digests recorded for `\(testCase.key)`; run with UPDATE_GOLDEN=1")
        #expect(digests == recorded)
    }

    /// Runs the case and digests every file it wrote.
    private static func render(_ testCase: Case) throws -> [String: String] {
        let fixture = try CommandFixture(fixture: testCase.fixture)
        let output = fixture.root.appendingPathComponent("out", isDirectory: true)
        let run = try fixture.run(["render", fixture.file.path] + testCase.flags + ["--output-dir", output.path])
        #expect(run.status == 0, "\(run.stderr)")

        var digests: [String: String] = [:]
        let enumerator = try #require(FileManager.default.enumerator(at: output, includingPropertiesForKeys: [.isRegularFileKey]))
        for case let url as URL in enumerator where try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true {
            let path = url.standardizedFileURL.path.replacingOccurrences(of: output.standardizedFileURL.path + "/", with: "")
            let bytes = try url.pathExtension == "pdf" ? withoutRunStamps(Data(contentsOf: url)) : Data(contentsOf: url)
            let hash = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
            digests["\(testCase.key) | \(path)"] = hash
        }
        return digests
    }

    /// A PDF with the stamps CoreGraphics writes differently on every run blanked out: the
    /// creation and modification dates and the file identifier. Each is replaced by as
    /// many `0`s, so every byte offset — and the cross-reference table — stays put.
    private static func withoutRunStamps(_ pdf: Data) throws -> Data {
        // Latin-1 maps every byte to one character and back, so binary streams survive.
        var text = try #require(String(data: pdf, encoding: .isoLatin1))
        for stamp in [#/\(D:[^)]*\)/#, #/\/ID\s*\[\s*<[0-9a-fA-F]+>\s*<[0-9a-fA-F]+>\s*\]/#] {
            text.replace(stamp) { match in String(repeating: "0", count: match.output.count) }
        }
        return try #require(text.data(using: .isoLatin1))
    }

    /// The manifest on disk, or an empty one.
    private static func manifest() throws -> [String: String] {
        guard FileManager.default.fileExists(atPath: manifestURL.path) else { return [:] }
        return try JSONDecoder().decode([String: String].self, from: Data(contentsOf: manifestURL))
    }

    /// Replaces the case's entries in the manifest. Parameterized cases run in parallel,
    /// so the read-modify-write is serialized.
    private static func record(_ digests: [String: String], for testCase: Case) throws {
        try manifestLock.withLock {
            var manifest = try manifest().filter { !$0.key.hasPrefix(testCase.key + " | ") }
            manifest.merge(digests) { $1 }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(manifest).write(to: manifestURL)
        }
    }

    /// Serializes ``record(_:for:)``.
    private static let manifestLock = NSLock()
}
