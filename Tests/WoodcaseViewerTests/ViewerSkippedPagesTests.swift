//
//  ViewerSkippedPagesTests.swift
//  WoodcaseViewerTests
//

import Foundation
import Testing
import Woodcase
@testable import WoodcaseViewer

/// The viewer lists and draws only a file's first page, and says so wherever it shows
/// the file.
@Suite(.serialized, .hangGuard)
struct ViewerSkippedPagesTests {
    private static let board = ##"{"type":"frame","id":"board","name":"Board","width":40,"height":40,"fill":"#FF0000"}"##
    private static let note = "has 2 pages"

    /// Serves a file of the given pages and reads the pages at `paths`, `{file}` standing
    /// for the file's id.
    private func html(pages: [String], paths: [String]) async throws -> [String] {
        let scratch = try ViewerFixtures.scratch()
        defer { try? FileManager.default.removeItem(at: scratch) }
        let file = scratch.appendingPathComponent("paged.pen")
        try Data(#"{"version":"2.26","children":[\#(pages.joined(separator: ","))]}"#.utf8).write(to: file)
        let server = ViewerServer(pages: { _ in ViewerPages.routes() })
        let port = try await server.start(files: [file], port: 0, log: ActivityLog(home: scratch))
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = ViewerFixtures.requestBudget
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        var result: [String] = []
        do {
            for path in paths {
                let address = path.replacingOccurrences(of: "{file}", with: ViewerFile(url: file).id)
                let (data, _) = try await session.data(from: URL(string: "http://127.0.0.1:\(port)\(address)")!)
                result.append(String(decoding: data, as: UTF8.self))
            }
        } catch {
            await server.stop()
            throw error
        }
        await server.stop()
        return result
    }

    private func page(_ id: String, _ children: String) -> String {
        #"{"type":"page","id":"\#(id)","name":"\#(id)","children":[\#(children)]}"#
    }

    @Test("The dashboard, the artboard page and the file list say pages were skipped")
    func saysSo() async throws {
        let pages = try await html(
            pages: [page("Home", Self.board), page("Parts", "")],
            paths: ["/", "/files/{file}", "/files"]
        )
        for html in pages {
            #expect(html.contains(Self.note))
        }
    }

    @Test("A file whose first page has no artboard says so too")
    func emptyFirstPage() async throws {
        let pages = try await html(pages: [page("Home", ""), page("Parts", Self.board)], paths: ["/files/{file}"])
        #expect(pages.first?.contains(Self.note) == true)
    }

    @Test("A file of one page says nothing")
    func silentForOnePage() async throws {
        let pages = try await html(pages: [page("Home", Self.board)], paths: ["/", "/files/{file}"])
        for html in pages {
            #expect(!html.contains("v-pages-note\""))
            #expect(!html.contains("pages ("))
        }
    }
}
