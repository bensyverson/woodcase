//
//  ViewerPageTabsLiveTests.swift
//  WoodcaseViewerTests
//

import Foundation
import Testing
import Woodcase
@testable import WoodcaseViewer

/// The page tabs follow the file while a viewer is open, and an empty page waits for its
/// own page rather than for any page's boards.
///
/// The fragment and the markers the script reads are asserted over HTTP here, so these
/// run without a browser; the script's use of them is asserted on its source and, on
/// macOS, end to end in ``ViewerPageTabsLiveBrowserTests``.
@Suite(.serialized, .hangGuard)
struct ViewerPageTabsLiveTests {
    static func board(_ id: String, x: Int) -> String {
        ##"{"type":"frame","id":"\##(id)","name":"\##(id)","x":\##(x),"y":0,"width":60,"height":40,"fill":"#FF0000"}"##
    }

    static func page(_ id: String, _ name: String, _ boards: [String]) -> String {
        #"{"type":"page","id":"\#(id)","name":"\#(name)","children":[\#(boards.joined(separator: ","))]}"#
    }

    static func document(_ pages: [String]) -> Data {
        Data(#"{"version":"2.26","children":[\#(pages.joined(separator: ","))]}"#.utf8)
    }

    /// Home and Parts hold boards; Empty holds none.
    static let pages = [
        page("Home", "Home", [board("h1", x: 0), board("h2", x: 100)]),
        page("Parts", "Parts", [board("p1", x: 0), board("p2", x: 100)]),
        page("Empty", "Empty", []),
    ]

    private func serving(
        _ pages: [String] = ViewerPageTabsLiveTests.pages,
        _ body: (_ get: @Sendable (String) async throws -> (Int, String), _ file: URL) async throws -> Void
    ) async throws {
        let scratch = try ViewerFixtures.scratch()
        defer { try? FileManager.default.removeItem(at: scratch) }
        let file = scratch.appendingPathComponent("tabs.pen")
        try Self.document(pages).write(to: file)
        let id = ViewerFile(url: file).id
        let server = ViewerServer(pages: { _ in ViewerPages.routes() })
        let port = try await server.start(files: [file], port: 0, log: ActivityLog(home: scratch))
        let session = URLSession(configuration: .ephemeral)
        let get: @Sendable (String) async throws -> (Int, String) = { [session] path in
            let address = path.replacingOccurrences(of: "{file}", with: id)
            let (data, response) = try await session.data(from: URL(string: "http://127.0.0.1:\(port)\(address)")!)
            return ((response as? HTTPURLResponse)?.statusCode ?? 0, String(decoding: data, as: UTF8.self))
        }
        do { try await body(get, file) } catch {
            session.invalidateAndCancel(); await server.stop(); throw error
        }
        session.invalidateAndCancel()
        await server.stop()
    }

    @Test("The script refreshes the page tabs from a change's pages")
    func tabsRefreshLive() {
        let script = ViewerScript.javaScript
        #expect(script.contains("payload.pages"))
        #expect(script.contains("/pages"))
        #expect(script.contains("v-pages"))
    }

    @Test("The empty-page wait reads only its own page")
    func emptyPageWaitsForItsOwnPage() {
        let script = ViewerScript.javaScript
        #expect(script.contains("emptyPage"))
        #expect(script.contains("data-boards") || script.contains("dataset.boards"))
        #expect(!script.contains("(payload.artboards || []).length > 0"))
    }

    @Test("The pages fragment is the tab slot, with the page on show as current")
    func pagesFragment() async throws {
        try await serving { get, _ in
            let (status, html) = try await get("/files/{file}/pages?page=Parts")
            #expect(status == 200)
            #expect(html.contains(#"id="v-pages""#))
            #expect(html.contains(#"data-current="Parts""#))
            #expect(html.contains(#"data-boards="2""#))
            #expect(html.contains("v-pagetabs"))
            #expect(html.contains("is-current"))
        }
    }

    @Test("Every file page carries the slot, so a one-page file can grow tabs")
    func slotOnEveryFilePage() async throws {
        let one = [Self.page("Home", "Home", [Self.board("h1", x: 0), Self.board("h2", x: 100)])]
        try await serving(one) { get, _ in
            for path in ["/files/{file}", "/files/{file}/artboards/h1"] {
                let (_, html) = try await get(path)
                #expect(html.contains(#"id="v-pages""#), "\(path)")
                #expect(!html.contains("v-pagetabs"), "\(path)")
            }
            let (status, html) = try await get("/files/{file}/pages")
            #expect(status == 200)
            #expect(html.contains(#"id="v-pages""#))
            #expect(!html.contains("v-pagetabs"))
        }
    }

    @Test("The fragment follows a rename, a reorder and an added page")
    func fragmentFollowsTheDocument() async throws {
        try await serving { get, file in
            let renamed = [
                Self.page("Parts", "Components", [Self.board("p1", x: 0), Self.board("p2", x: 100)]),
                Self.pages[0],
                Self.page("New", "Brand new", []),
            ]
            try Self.document(renamed).write(to: file)
            await waitUntil("the renamed page to show") {
                await (try? get("/files/{file}/pages?page=Home").1.contains("Components")) == true
            }
            let (status, html) = try await get("/files/{file}/pages?page=Home")
            #expect(status == 200)
            let components = try #require(html.range(of: "Components"))
            let home = try #require(html.range(of: ">Home"))
            #expect(components.lowerBound < home.lowerBound)
            #expect(html.contains("Brand new"))
            #expect(!html.contains("Nothing here"))
            #expect(html.contains(#"data-current="Home""#))
        }
    }

    @Test("The fragment for a page that no longer exists is a 404, which the script reads as stale")
    func fragmentForDeletedPage() async throws {
        try await serving { get, file in
            #expect(try await get("/files/{file}/pages?page=Parts").0 == 200)
            try Self.document([Self.pages[0], Self.pages[2]]).write(to: file)
            // The server learns of the write from its file watcher, not at once.
            await waitUntil("the deleted page's fragment to 404") {
                await (try? get("/files/{file}/pages?page=Parts").0) == 404
            }
        }
    }

    @Test("The fragment says how many boards the page on show holds, which is what an empty page waits on")
    func fragmentCountsBoards() async throws {
        try await serving { get, file in
            let (_, empty) = try await get("/files/{file}/pages?page=Empty")
            #expect(empty.contains(#"data-boards="0""#))
            try Self.document([
                Self.pages[0], Self.pages[1],
                Self.page("Empty", "Empty", [Self.board("e1", x: 0)]),
            ]).write(to: file)
            await waitUntil("the filled page to count its board") {
                await (try? get("/files/{file}/pages?page=Empty").1.contains(#"data-boards="1""#)) == true
            }
        }
    }

    @Test("An empty page names its own page")
    func emptyPageMarker() async throws {
        try await serving { get, _ in
            let (_, html) = try await get("/files/{file}?page=Empty")
            #expect(html.contains(#"data-empty-page="Empty""#))
            #expect(html.contains(#"data-current="Empty""#))
        }
    }
}
