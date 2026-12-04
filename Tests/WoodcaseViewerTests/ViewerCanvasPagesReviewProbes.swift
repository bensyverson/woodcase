//
//  ViewerCanvasPagesReviewProbes.swift
//  WoodcaseViewerTests
//

import Foundation
import Testing
import Woodcase
@testable import WoodcaseViewer

/// Review probes for page switching: hostile `?page=` values and hostile page ids and names.
@Suite(.serialized, .hangGuard)
struct ViewerCanvasPagesReviewProbes {
    private final class NoFollow: NSObject, URLSessionTaskDelegate, Sendable {
        func urlSession(
            _: URLSession, task _: URLSessionTask, willPerformHTTPRedirection _: HTTPURLResponse,
            newRequest _: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
        ) {
            completionHandler(nil)
        }
    }

    private static let hostileName = #"<img src=x onerror=alert(1)>"&'"#
    private static let hostileID = "a b&c=d"

    private func serving(_ body: (_ get: (String) async throws -> (Int, String?, String), _ id: String) async throws -> Void) async throws {
        let scratch = try ViewerFixtures.scratch()
        defer { try? FileManager.default.removeItem(at: scratch) }
        let file = scratch.appendingPathComponent("hostile.pen")
        let pageA = ##"{"type":"page","id":"P1","name":"One","children":[{"type":"frame","id":"b1","name":"B1","x":0,"y":0,"width":60,"height":40,"fill":"#FF0000"},{"type":"frame","id":"b1x","name":"B1x","x":100,"y":0,"width":60,"height":40,"fill":"#FF0000"}]}"##
        let pageB = ##"{"type":"page","id":"\##(Self.hostileID)","name":"\##(Self.hostileName.replacingOccurrences(of: "\"", with: "\\\""))","children":[{"type":"frame","id":"b2","name":"B2","x":0,"y":0,"width":60,"height":40,"fill":"#00FF00"},{"type":"frame","id":"b2x","name":"B2x","x":100,"y":0,"width":60,"height":40,"fill":"#00FF00"}]}"##
        try Data(#"{"version":"2.26","children":[\#(pageA),\#(pageB)]}"#.utf8).write(to: file)
        let id = ViewerFile(url: file).id
        let server = ViewerServer(pages: { _ in ViewerPages.routes() })
        let port = try await server.start(files: [file], port: 0, log: ActivityLog(home: scratch))
        let session = URLSession(configuration: .ephemeral)
        let get: (String) async throws -> (Int, String?, String) = { path in
            let address = path.replacingOccurrences(of: "{file}", with: id)
            let (data, response) = try await session.data(from: URL(string: "http://127.0.0.1:\(port)\(address)")!, delegate: NoFollow())
            let http = response as? HTTPURLResponse
            return (http?.statusCode ?? 0, http?.value(forHTTPHeaderField: "Location"), String(decoding: data, as: UTF8.self) + "\nCT:" + (http?.value(forHTTPHeaderField: "Content-Type") ?? "") + " NS:" + (http?.value(forHTTPHeaderField: "X-Content-Type-Options") ?? ""))
        }
        do { try await body(get, id) } catch {
            session.invalidateAndCancel(); await server.stop(); throw error
        }
        session.invalidateAndCancel()
        await server.stop()
    }

    @Test("A hostile page id and name are escaped in tabs, and the tab links round-trip")
    func hostilePageIsEscaped() async throws {
        try await serving { get, _ in
            let (status, _, html) = try await get("/files/{file}")
            #expect(status == 200)
            // Text content is entity-escaped; inside a quoted attribute `<` is inert, so the
            // test is that no quote escapes an attribute and that the label text is escaped.
            #expect(html.contains("&lt;img src=x"))
            #expect(!html.contains(#"title="<img src=x onerror=alert(1)>""#))
            let (s2, _, tabbed) = try await get("/files/{file}?page=a%20b%26c%3Dd")
            #expect(s2 == 200)
            #expect(tabbed.contains("b2x"))
            #expect(tabbed.contains("&lt;img src=x"))
        }
    }

    @Test("A hostile ?page= on a fragment is escaped, never echoed raw")
    func hostileQueryOnFragments() async throws {
        try await serving { get, _ in
            let hostile = "%22%3E%3Cscript%3Ealert(1)%3C%2Fscript%3E"
            for path in ["follow", "map", "artboards"] {
                let (status, _, html) = try await get("/files/{file}/\(path)?page=\(hostile)")
                // Either an inert JSON error, or HTML whose attribute value kept its quote escaped.
                #expect(status == 404 || html.contains("value=\"&quot;>"), "fragment \(path) status \(status)")
            }
            let (status, location, html) = try await get("/files/{file}?page=\(hostile)")
            #expect(status == 303)
            #expect(location?.hasPrefix("/files/") == true)
            #expect(html.isEmpty || !html.contains("<script>alert(1)"))
        }
    }

    @Test("Redirect for stale page stays same-origin and carries no CR/LF, for protocol-relative and CRLF values")
    func redirectIsSameOrigin() async throws {
        try await serving { get, _ in
            for hostile in ["//evil.example", "https://evil.example", "x%0d%0aSet-Cookie:%20a=b", "%2F%2Fevil.example"] {
                let (status, location, _) = try await get("/files/{file}?page=\(hostile)&node=n%0d%0aX:1")
                #expect(status == 303, "\(hostile)")
                let target = try #require(location, "\(hostile)")
                #expect(target.hasPrefix("/files/") && !target.hasPrefix("//"), "\(target)")
                #expect(!target.contains("\r") && !target.contains("\n"), "\(target)")
                #expect(!target.contains("evil"), "\(target)")
            }
        }
    }

    @Test("The follow fragment on a page-2 map keeps the page in its form")
    func followFragmentKeepsPage() async throws {
        try await serving { get, _ in
            let (_, _, html) = try await get("/files/{file}/follow?page=a%20b%26c%3Dd")
            #expect(html.contains(#"name="page""#))
        }
    }

    @Test("The script refreshes the page tabs from a change's pages", .disabled("to file: the script never reads payload.pages, so a page added or removed while a viewer is open shows no tab change until reload"))
    func tabsRefreshLive() {
        #expect(ViewerScript.javaScript.contains("payload.pages"))
    }

    @Test("The empty-page wait reads only its own page", .disabled("to file: an empty page waits for payload.artboards, which holds every page's boards, so a viewer on an empty page 2 reloads on every edit to page 1"))
    func emptyPageWaitsForItsOwnPage() {
        #expect(ViewerScript.javaScript.contains("changedPages") || ViewerScript.javaScript.contains("data-empty-page"))
    }
}
