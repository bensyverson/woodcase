//
//  PenFileTransactionLooseNodeTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
import Woodcase

/// Pins how a write treats a 2.26 file whose nodes sit outside any page (leaf `Er9ab1`).
///
/// The read moves those nodes into a page in memory, and the document revision ignores
/// the page Pen would make for a file with none, so the wrapper alone is not a change. An
/// edit that changes nothing therefore writes nothing and keeps the revision; one that
/// changes something writes the file page-wrapped and moves the revision.
struct PenFileTransactionLooseNodeTests {
    /// A 2.26 file with one node at the root, outside any page.
    private static let loose = #"""
    {"version":"2.26","children":[{"id":"T1","type":"text","name":"Label","content":"Go"}]}
    """#

    /// Writes ``loose`` to a fresh directory, runs `body` on it, and cleans up.
    private func withLooseFile<T>(_ body: (URL) async throws -> T) async throws -> T {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("PenFileTransactionLooseNodeTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("loose.pen")
        try Data(Self.loose.utf8).write(to: url)
        return try await body(url)
    }

    /// Sets the text node's content.
    private static func setContent(_ content: String, in document: EditableDocument) throws {
        guard case var .text(data) = try #require(document.nodes["T1"]).kind else {
            Issue.record("T1 is not text")
            return
        }
        data.content = .literal(content)
        try document.apply(.updateKind(EditOperation.UpdateKind(nodeID: "T1", kind: .text(data))))
    }

    /// The document revision of the file as it is on disk.
    private func revision(at url: URL) throws -> String {
        try EditableDocument(from: PenParser.parse(contentsOf: url)).documentRevision
    }

    @Test("An edit that changes nothing writes nothing and keeps the revision")
    func noOpEditKeepsFileAndRevision() async throws {
        try await withLooseFile { url in
            let before = try Data(contentsOf: url)
            let revision = try revision(at: url)

            let outcome = try await PenFileTransaction.run(at: url) { document in
                try Self.setContent("Go", in: document)
                return document.documentRevision
            }

            #expect(outcome.didWrite == false)
            #expect(outcome.value == revision)
            try #expect(Data(contentsOf: url) == before)
        }
    }

    @Test("An edit that changes the document writes it page-wrapped and moves the revision")
    func realEditWritesPageAndMovesRevision() async throws {
        try await withLooseFile { url in
            let revision = try revision(at: url)

            let outcome = try await PenFileTransaction.run(at: url) { document in
                try Self.setContent("Stop", in: document)
                return document.documentRevision
            }

            #expect(outcome.didWrite)
            #expect(outcome.value != revision)
            try #expect(self.revision(at: url) == outcome.value)
            let written = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
            let roots = try #require(written["children"] as? [[String: Any]])
            #expect(roots.map { $0["type"] as? String } == ["page"])
        }
    }
}
