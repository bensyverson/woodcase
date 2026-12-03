//
//  BoardRenderBench.swift
//  WoodcaseBench
//

import Foundation
import Woodcase
import WoodcasePerfFixtures

/// What a thumbnail costs: ``PenBoardRenderer`` drawing the first board in reading order,
/// against settling the whole document and drawing every board.
///
/// Quick Look gives a thumbnail a short budget, so ``PenBoardSelection/first`` settles
/// only the topmost board and the first one, cut out of the document. The bench times,
/// offline (no font or image download, as a sandboxed extension runs):
///
/// - `read`: parse and expand the file, which every path pays;
/// - `first`: settle and draw the first board at scale 1, the thumbnail;
/// - `whole-one`: settle the whole document but draw only that board, what the thumbnail
///   would cost without the cut;
/// - `whole-all`: settle the whole document and draw every board, the spacebar preview.
///
/// With no argument it times eight copies of ``PerfBoardFixture``'s artboard in a 4×2
/// grid, Penumbra's perf board (2,464 nodes); pass a path to time a real file, such as
/// Penumbra's `.derived/perf-board/perf-large.pen` (`scripts/perf-board`).
enum BoardRenderBench {
    /// The bench.
    static let bench = Bench(
        name: "board-render",
        summary: "the first board in reading order vs. the whole document, settled and drawn offline",
        arguments: "[file.pen]",
        run: { arguments in try await run(arguments) }
    )

    private static func run(_ arguments: [String]) async throws {
        let synthesized = arguments.isEmpty ? try perfBoard() : nil
        let url = synthesized ?? URL(fileURLWithPath: arguments[0])
        defer { synthesized.map { try? FileManager.default.removeItem(at: $0) } }
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("BoardRenderBench-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: scratch) }
        // Fresh caches and a fetcher that refuses: offline never asks, and nothing here may.
        let options = PenBoardRenderOptions(
            network: .offline,
            fonts: GoogleFontResolver(cache: GoogleFontCache(rootDirectory: scratch.appendingPathComponent("fonts")), fetcher: Refusing()),
            images: RemoteImageResolver(cache: RemoteImageCache(rootDirectory: scratch.appendingPathComponent("images")), fetcher: Refusing())
        )

        var source = try await PenBoardSource.read(at: url)
        let boardCount = source.document.firstPageChildren.count {
            if case .frame = $0.kind {
                true
            } else {
                false
            }
        }
        print("PROBE board-render file \(url.lastPathComponent) boards \(boardCount)")

        try await BenchClock.measureAsync("board-render read", runs: 5) {
            source = try await PenBoardSource.read(at: url)
        }
        try await BenchClock.measureAsync("board-render first", runs: 5) {
            let scene = await PenBoardRenderer.prepare(source, boards: .first, options: options)
            _ = try scene.png(scale: 1)
        }
        let first = await PenBoardRenderer.prepare(source, boards: .first, options: options).boards.map(\.id)
        try await BenchClock.measureAsync("board-render whole-one", runs: 5) {
            var scene = await PenBoardRenderer.prepare(source, boards: .all, options: options)
            scene.boards = scene.boards.filter { first.contains($0.id) }
            _ = try scene.png(scale: 1)
        }
        try await BenchClock.measureAsync("board-render whole-all", runs: 5) {
            let scene = await PenBoardRenderer.prepare(source, boards: .all, options: options)
            _ = try scene.png(scale: 1)
        }
    }

    /// Writes the eight-artboard perf board to a temporary file and returns its URL.
    private static func perfBoard() throws -> URL {
        let artboard = try JSONSerialization.jsonObject(with: JSONEncoder().encode(PerfBoardFixture.document())) as? [String: Any]
        let template = try (artboard?["children"] as? [[String: Any]])?.first
            ?? { throw Bench.UsageError(description: "PerfBoardFixture has no artboard") }()
        var children: [[String: Any]] = []
        for row in 0 ..< 2 {
            for column in 0 ..< 4 {
                var copy = suffixed(template, "-\(row)\(column)")
                copy["x"] = column * 1400
                copy["y"] = row * 1200
                children.append(copy)
            }
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("BoardRenderBench-perf-board-\(UUID().uuidString).pen")
        try JSONSerialization.data(withJSONObject: ["version": "2.20", "children": children]).write(to: url)
        return url
    }

    /// The node with every id in its subtree suffixed, so copies stay unique.
    private static func suffixed(_ node: [String: Any], _ suffix: String) -> [String: Any] {
        var node = node
        if let id = node["id"] as? String {
            node["id"] = id + suffix
        }
        if let children = node["children"] as? [[String: Any]] {
            node["children"] = children.map { suffixed($0, suffix) }
        }
        return node
    }

    /// A fetcher that refuses every request.
    private struct Refusing: RemoteDataFetching {
        func fetch(url _: URL) async throws -> Data {
            throw RemoteFetchError.httpError(statusCode: 404)
        }
    }
}
