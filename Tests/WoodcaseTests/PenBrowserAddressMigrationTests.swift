//
//  PenBrowserAddressMigrationTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Reading a file older than 2.24 completes a bare browser address, and reading one
/// older than 2.26 drops `layoutIncludeStroke`, both as Pen 0.3.22 does when it saves.
struct PenBrowserAddressMigrationTests {
    private func url(_ written: String, version: String) throws -> String? {
        let escaped = try String(decoding: JSONEncoder().encode(written), as: UTF8.self)
        let document = try PenParser.parse(
            #"{"version":"\#(version)","children":[{"type":"browser","id":"b","width":10,"height":10,"url":\#(escaped)}]}"#
        )
        guard case let .browser(data) = document.pages[0].children.first?.kind else { return nil }
        return data.url
    }

    /// Pen 0.3.22's save of each address in a 2.21 file.
    @Test("A bare address gains a scheme", arguments: [
        ("example.com", "https://example.com"),
        ("./local.html", "https://./local.html"),
        ("local.html", "https://local.html"),
        ("localhost:3000/a", "http://localhost:3000/a"),
        ("LOCALHOST", "http://LOCALHOST"),
        ("localhost?q", "http://localhost?q"),
        ("sub.localhost", "http://sub.localhost"),
        ("127.0.0.1:80", "http://127.0.0.1:80"),
        ("8.8.8.8", "http://8.8.8.8"),
        ("999.1.1.1", "http://999.1.1.1"),
        ("[::1]:80", "http://[::1]:80"),
        ("localhost.com", "https://localhost.com"),
        ("1.2.3", "https://1.2.3"),
        ("10.0.0.1.nip.io", "https://10.0.0.1.nip.io"),
        ("user@host.com", "https://user@host.com"),
        ("x.com:80/p", "https://x.com:80/p"),
        ("a.com?u=http://b.com", "https://a.com?u=http://b.com"),
        ("javascript:alert(1)", "https://javascript:alert(1)"),
        ("http:foo", "https://http:foo"),
        ("vscode:x", "https://vscode:x"),
        ("$u", "https://$u"),
        ("  ", "https://  "),
    ])
    func completes(written: String, expected: String) throws {
        #expect(try url(written, version: "2.21") == expected)
    }

    @Test("An address with a scheme, and a local path, stay as written", arguments: [
        "https://a.com", "http://a.com", "HTTPS://x.com", "ftp://x", "chrome://x", "myapp://x",
        "about:blank", "data:text/html,x", "mailto:a@b.c", "tel:123",
        "/abs/x.html", "file:///x", "//proto.com", "C:\\x",
    ])
    func keeps(written: String) throws {
        #expect(try url(written, version: "2.21") == written)
    }

    @Test("An empty address is removed")
    func empty() throws {
        #expect(try url("", version: "2.22") == nil)
    }

    @Test("2.21 to 2.23 files complete addresses; 2.24 and later keep them",
          arguments: [("2.21", "https://example.com"), ("2.22", "https://example.com"), ("2.23", "https://example.com"),
                      ("2.24", "example.com"), ("2.25", "example.com"), ("2.26", "example.com")])
    func versions(version: String, expected: String) throws {
        #expect(try url("example.com", version: version) == expected)
    }

    @Test("layoutIncludeStroke is dropped from a file older than 2.26, with a notice",
          arguments: ["2.17", "2.21", "2.25"])
    func dropsLayoutIncludeStroke(version: String) throws {
        let diagnostics = PenDiagnosticCollector()
        let document = try PenParser.parse(
            #"{"version":"\#(version)","children":[{"type":"frame","id":"f","layoutIncludeStroke":true}]}"#,
            diagnostics: diagnostics
        )
        #expect(document.pages[0].children.first?.extras["layoutIncludeStroke"] == nil)
        #expect(diagnostics.diagnostics.contains { $0.message.contains("layoutIncludeStroke") })
    }

    @Test("A 2.26 file's layoutIncludeStroke is an unknown key like any other, and kept")
    func keepsUnknownInCurrent() throws {
        let document = try PenParser.parse(
            #"{"version":"2.26","children":[{"type":"page","id":"p","children":[{"type":"frame","id":"f","layoutIncludeStroke":true}]}]}"#
        )
        #expect(document.pages[0].children.first?.extras["layoutIncludeStroke"] == .bool(true))
    }
}
