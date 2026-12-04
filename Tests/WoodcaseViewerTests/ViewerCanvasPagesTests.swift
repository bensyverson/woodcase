//
//  ViewerCanvasPagesTests.swift
//  WoodcaseViewerTests
//

import Foundation
import Testing
import Woodcase
@testable import WoodcaseViewer

/// The viewer lists a multi-page file's pages, switches between them, and names the page
/// in deep links and live updates.
@Suite(.serialized, .hangGuard)
struct ViewerCanvasPagesTests {
    private static func board(_ id: String, _ name: String, x: Int, fill: String) -> String {
        """
        {"type":"frame","id":"\(id)","name":"\(name)","x":\(x),"y":0,"width":60,"height":40,"fill":"\(fill)",
        "children":[{"type":"text","id":"\(id)Txt","content":"\(name)","fontSize":12,"fill":"#FFFFFF"}]}
        """
    }

    private static func page(_ id: String, _ name: String, _ children: String) -> String {
        #"{"type":"page","id":"\#(id)","name":"\#(name)","children":[\#(children)]}"#
    }

    /// Home holds `home1` and `home2`; Parts holds `part1` and `part2` at the same
    /// coordinates; Empty holds nothing.
    private static let twoPages = [
        page("Home", "Home", [board("home1", "Home One", x: 0, fill: "#FF0000"),
                              board("home2", "Home Two", x: 100, fill: "#00FF00")].joined(separator: ",")),
        page("Parts", "Parts", [board("part1", "Part One", x: 0, fill: "#0000FF"),
                                board("part2", "Part Two", x: 100, fill: "#FFFF00")].joined(separator: ",")),
        page("Empty", "Nothing here", ""),
    ]

    /// What one request answered.
    private struct Answer {
        let status: Int
        let location: String?
        let text: String
        let data: Data
    }

    /// A served file and a client for it.
    private struct Bench {
        let scratch: URL
        let file: URL
        let server: ViewerServer
        let port: UInt16
        let session: URLSession
        let id: String

        init(pages: [String], themes: String = "") async throws {
            scratch = try ViewerFixtures.scratch()
            file = scratch.appendingPathComponent("paged.pen")
            try Data(#"{"version":"2.26"\#(themes),"children":[\#(pages.joined(separator: ","))]}"#.utf8).write(to: file)
            id = ViewerFile(url: file).id
            server = ViewerServer(pages: { _ in ViewerPages.routes() })
            port = try await server.start(files: [file], port: 0, log: ActivityLog(home: scratch))
            let configuration = URLSessionConfiguration.ephemeral
            configuration.timeoutIntervalForRequest = ViewerFixtures.requestBudget
            session = URLSession(configuration: configuration)
        }

        /// GETs a path, `{file}` standing for the file's id.
        func get(_ path: String) async throws -> Answer {
            let address = path.replacingOccurrences(of: "{file}", with: id)
            let (data, response) = try await session.data(
                from: URL(string: "http://127.0.0.1:\(port)\(address)")!, delegate: NoRedirect()
            )
            let http = response as? HTTPURLResponse
            return Answer(status: http?.statusCode ?? 0, location: http?.value(forHTTPHeaderField: "Location"), text: String(decoding: data, as: UTF8.self), data: data)
        }

        func stop() async {
            session.invalidateAndCancel()
            await server.stop()
            try? FileManager.default.removeItem(at: scratch)
        }
    }

    /// Runs `body` over a served file and always stops the server.
    private func serving(
        _ pages: [String] = ViewerCanvasPagesTests.twoPages,
        _ body: (Bench) async throws -> Void
    ) async throws {
        let bench = try await Bench(pages: pages)
        do {
            try await body(bench)
        } catch {
            await bench.stop()
            throw error
        }
        await bench.stop()
    }

    // MARK: - The page list

    @Test("GET /files lists the pages, and every artboard names the page it is on")
    func fileListNamesPages() async throws {
        try await serving { bench in
            let answer = try await bench.get("/files")
            let report = try ViewerJSON.decoder.decode(FileListReport.self, from: answer.data)
            let summary = try #require(report.files.first)
            #expect(summary.pages.map(\.id) == ["Home", "Parts", "Empty"])
            #expect(summary.pages.map(\.name) == ["Home", "Parts", "Nothing here"])
            #expect(summary.artboards.map(\.id) == ["home1", "home2", "part1", "part2"])
            #expect(summary.artboards.map(\.canvasPageID) == ["Home", "Home", "Parts", "Parts"])
        }
    }

    @Test("A prepared document answers for each page, and finds a later page's node")
    func preparedDocumentPages() async throws {
        try await serving { bench in
            let prepared = try await ViewerFixtures.renders().prepared(ViewerFile(url: bench.file))
            #expect(prepared.artboards(onPage: "Parts").map(\.id) == ["part1", "part2"])
            #expect(prepared.artboards(onPage: "Empty").isEmpty)
            #expect(prepared.artboardIDs(containing: ["part2Txt"]) == ["part2"])
            #expect(prepared.canvasPage(id: "Parts")?.label == "Parts")
        }
    }

    // MARK: - The switcher and the boards

    @Test("The map of a file lists the first page's boards and a switcher to the others")
    func mapShowsFirstPageAndSwitcher() async throws {
        try await serving { bench in
            let html = try await bench.get("/files/{file}").text
            #expect(html.contains("v-pagetabs"))
            #expect(html.contains("/files/\(bench.id)?page=Parts"))
            #expect(html.contains("Nothing here"))
            #expect(html.contains("home1"))
            #expect(!html.contains("part1"))
            #expect(!html.contains("first page only"))
        }
    }

    @Test("?page= shows that page's boards and marks it as the current one")
    func laterPageBoards() async throws {
        try await serving { bench in
            let html = try await bench.get("/files/{file}?page=Parts").text
            #expect(html.contains("part1"))
            #expect(html.contains("part2"))
            #expect(!html.contains("home1"))
            #expect(html.contains(#"aria-current="page""#))
            #expect(html.contains("Part One"))
        }
    }

    @Test("The artboard list fragment follows ?page= too, which is how a live update stays on the page")
    func listFragmentNamesThePage() async throws {
        try await serving { bench in
            let parts = try await bench.get("/files/{file}/artboards?page=Parts").text
            #expect(parts.contains("part1") && !parts.contains("home1"))
            let map = try await bench.get("/files/{file}/map?page=Parts").text
            #expect(map.contains("part1") && !map.contains("home1"))
        }
    }

    @Test("The map's forms submit the page on show, so changing the theme keeps it")
    func formsKeepThePage() async throws {
        let bench = try await Bench(pages: Self.twoPages, themes: #","themes":{"Mode":["light","dark"]}"#)
        do {
            let html = try await bench.get("/files/{file}?page=Parts").text
            #expect(html.contains("v-theme-axis"))
            #expect(html.contains(#"name="page""#) && html.contains(#"value="Parts""#))
        } catch {
            await bench.stop()
            throw error
        }
        await bench.stop()
    }

    @Test("A page the file no longer has redirects to the file's map, not a dead end")
    func unknownPageRedirects() async throws {
        try await serving { bench in
            let answer = try await bench.get("/files/{file}?page=Nope")
            #expect(answer.status == 303)
            #expect(answer.location == "/files/\(bench.id)")
            let themed = try await bench.get("/files/{file}?page=Nope&theme=Mode%3Adark")
            #expect(themed.status == 303)
            #expect(themed.location == "/files/\(bench.id)?theme=Mode%3Adark")
            // A fragment cannot follow a redirect into another page, so it stays a 404.
            let fragment = try await bench.get("/files/{file}/map?page=Nope")
            #expect(fragment.status == 404)
            #expect(fragment.text.contains("Parts"))
        }
    }

    @Test("A page with no boards says so and still offers the switcher")
    func emptyPage() async throws {
        try await serving { bench in
            let answer = try await bench.get("/files/{file}?page=Empty")
            #expect(answer.status == 200)
            #expect(answer.text.contains("v-pagetabs"))
            #expect(answer.text.contains("/files/\(bench.id)?page=Home"))
        }
    }

    // MARK: - Deep links

    @Test("A link to a later page's artboard opens it on its own page, with the way back to that page's map")
    func artboardDeepLink() async throws {
        try await serving { bench in
            let html = try await bench.get("/files/{file}/artboards/part1").text
            #expect(html.contains("v-pagetabs"))
            #expect(html.contains(#"aria-current="page""#))
            // The map crumb returns to the page the artboard is on, not to the first.
            #expect(html.contains("/files/\(bench.id)?page=Parts"))
            // The list beside the render names this page's boards only.
            #expect(html.contains("part2"))
            #expect(!html.contains("home2"))
        }
    }

    @Test("?node= on the file's address opens the artboard holding it, whichever page that is on")
    func nodeDeepLinkCrossesPages() async throws {
        try await serving { bench in
            let html = try await bench.get("/files/{file}?node=part2Txt").text
            #expect(html.contains("v-stage"))
            #expect(html.contains("/files/\(bench.id)/artboards/part2.png"))
        }
    }

    @Test("A later page's artboard renders, has an outline, a tree and generated code")
    func laterPageEndpoints() async throws {
        try await serving { bench in
            let png = try await bench.get("/files/{file}/artboards/part1.png")
            #expect(png.status == 200)
            #expect(png.data.starts(with: [0x89, 0x50, 0x4E, 0x47]))

            let outline = try await bench.get("/files/{file}/artboards/part1/outline")
            #expect(outline.status == 200)
            #expect(outline.text.contains("part1Txt"))

            let tree = try await bench.get("/files/{file}/tree.json?node=part1")
            #expect(tree.status == 200)
            #expect(tree.text.contains("part1Txt"))

            let export = try await bench.get("/files/{file}/artboards/part1/export?format=pdf")
            #expect(export.status == 200)

            let code = try await bench.get("/files/{file}/artboards/part1/code")
            #expect(code.status == 200)
            #expect(code.text.contains("Part"))
        }
    }

    // MARK: - One page

    @Test("A file of one page has no switcher, as before")
    func onePageLooksAsToday() async throws {
        let one = [Self.page("Home", "Home", [
            Self.board("home1", "Home One", x: 0, fill: "#FF0000"),
            Self.board("home2", "Home Two", x: 100, fill: "#00FF00"),
        ].joined(separator: ","))]
        try await serving(one) { bench in
            for path in ["/", "/files/{file}", "/files/{file}/artboards/home1"] {
                let html = try await bench.get(path).text
                #expect(!html.contains("v-pagetabs"), "\(path)")
                #expect(!html.contains("first page only"), "\(path)")
            }
        }
    }

    @Test("The dashboard says how many pages a file has")
    func dashboardCountsPages() async throws {
        try await serving { bench in
            let html = try await bench.get("/").text
            #expect(html.contains("3 pages"))
        }
    }

    // MARK: - Live updates

    @Test("A change names the pages, and the page the write touched")
    func changeNamesThePage() async throws {
        let scratch = try ViewerFixtures.scratch()
        defer { try? FileManager.default.removeItem(at: scratch) }
        let file = scratch.appendingPathComponent("paged.pen")
        try Data(#"{"version":"2.26","children":[\#(Self.twoPages.joined(separator: ","))]}"#.utf8).write(to: file)
        let context = ViewerFixtures.context(files: [file], home: scratch)
        let recorder = ChangeRecorder()
        await context.events.add(recorder)
        let coordinator = ChangeCoordinator(
            context: context, matchWindow: .milliseconds(300), pollInterval: .milliseconds(20)
        )

        await coordinator.logged(ActivityEvent(
            time: Date(), identity: "ana", file: file,
            op: .set, nodes: ["part2Txt"], paths: ["Parts/Part Two/Part Two"], revision: "r1"
        ))
        await coordinator.fileChanged(file)

        let change = try #require(await recorder.changes().first)
        #expect(change.pages == ["Home", "Parts", "Empty"])
        #expect(change.changedArtboards == ["part2"])
        #expect(change.changedPages == ["Parts"])
        #expect(change.artboards == ["home1", "home2", "part1", "part2"])
    }
}

/// An SSE client that keeps what it was written, read back as changes.
private actor ChangeRecorder: SSEWriter {
    private var writes: [String] = []

    func write(_ text: String) async -> Bool {
        writes.append(text)
        return true
    }

    func close() async {}

    func changes() -> [ViewerChange] {
        writes.compactMap { text in
            guard text.contains("event: \(SSEEvent.Name.change.rawValue)\n") else { return nil }
            let json = text
                .split(separator: "\n", omittingEmptySubsequences: false)
                .filter { $0.hasPrefix("data: ") }
                .map { $0.dropFirst("data: ".count) }
                .joined(separator: "\n")
            return try? ViewerJSON.decoder.decode(ViewerChange.self, from: Data(json.utf8))
        }
    }
}

/// Hands a redirect back to the test instead of following it.
private final class NoRedirect: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(
        _: URLSession, task _: URLSessionTask, willPerformHTTPRedirection _: HTTPURLResponse,
        newRequest _: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}
