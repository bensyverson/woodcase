//
//  PenFileTransactionDiagnosticsTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
import Woodcase

/// A write hands its parse's diagnostics to the caller's collector, so what the read's
/// migration dropped — and the write then drops from disk — can be said (leaf `VDu3JO`).
struct PenFileTransactionDiagnosticsTests {
    /// A 2.21 file whose prompt carries everything the 2.22 migration drops.
    private static let promptFile = """
    {"version": "2.21", "children": [
        {"id": "Pr01", "type": "prompt", "content": "Make it primary", "model": "claude-opus",
         "metadata": {"type": "woodcase", "woodcase": {"state": "queued", "requestedBy": "ben"}}}
    ]}
    """

    /// Writes `contents` to a fresh directory, runs `body` on it, and cleans up.
    private func withFile<T>(_ contents: String, _ body: (URL) async throws -> T) async throws -> T {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("PenFileTransactionDiagnosticsTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("file.pen")
        try Data(contents.utf8).write(to: url)
        return try await body(url)
    }

    @Test("A write's collector hears what the migration dropped")
    func collectsTheDrop() async throws {
        try await withFile(Self.promptFile) { url in
            let diagnostics = PenDiagnosticCollector()
            let log = ActivityLog(home: url.deletingLastPathComponent().appendingPathComponent("home"))

            try await PenFileTransaction.run(at: url, identity: "ana", log: log, diagnostics: diagnostics) { document, recorder in
                var common = try #require(document.nodes["Pr01"]).common
                common.name = "Renamed"
                try recorder.apply(.updateCommon(EditOperation.UpdateCommon(nodeID: "Pr01", common: common)))
            }

            let drop = try #require(diagnostics.diagnostics.first { $0.nodeID == "Pr01" })
            #expect(drop.stage == .migration)
            #expect(drop.severity == .warning)
            #expect(drop.message.contains(#"model "claude-opus""#))
            #expect(drop.message.contains(#"state "queued""#))
            #expect(drop.message.contains(#"requestedBy "ben""#))
        }
    }
}
