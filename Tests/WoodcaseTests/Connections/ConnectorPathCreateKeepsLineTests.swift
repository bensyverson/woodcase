//
//  ConnectorPathCreateKeepsLineTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
import Woodcase

/// A writer that makes a new file from an old one keeps the line the old one drew for a
/// connector Woodcase cannot route (here a dangling end).
struct ConnectorPathCreateKeepsLineTests {
    private static let json = ##"""
    {"version":"\##(PenDocument.currentFormatVersion)","children":[
    {"id":"A","type":"rectangle","x":0,"y":0,"width":100,"height":50},
    {"id":"C","type":"path","geometry":"M0 0 L40 40","x":7,"y":9,"width":40,"height":40,"stroke":"#18181B",
     "metadata":{"type":"woodcase","woodcase":{"connector":{"source":{"path":"A","anchor":"right"},"target":{"path":"Gone","anchor":"left"}}}}}]}
    """##

    private static func scratch() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("keeps-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private static func log(in directory: URL) -> ActivityLog {
        ActivityLog(home: directory.appendingPathComponent("log", isDirectory: true), origin: .directory)
    }

    @Test("Converting a file to a bundle keeps a dangling connector's line")
    func convertKeepsLine() async throws {
        let directory = try Self.scratch()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("doc.pen")
        try Data(Self.json.utf8).write(to: url)
        let bundle = directory.appendingPathComponent("doc.umbra")
        let report = try await PenBundle.convert(url, to: bundle, identity: nil)
        let written = try String(contentsOf: report.document, encoding: .utf8)
        #expect(written.contains("M0 0 L40 40"), "\(written)")
    }

    @Test("Exporting a bundle keeps a dangling connector's line")
    func exportKeepsLine() async throws {
        let directory = try Self.scratch()
        defer { try? FileManager.default.removeItem(at: directory) }
        let bundle = directory.appendingPathComponent("doc.umbra")
        try FileManager.default.createDirectory(at: bundle, withIntermediateDirectories: true)
        try Data(Self.json.utf8).write(to: bundle.appendingPathComponent("document.pen"))
        let report = try await PenBundle.export(
            bundle, to: directory.appendingPathComponent("out"), identity: nil, history: .omitted
        )
        let written = try String(contentsOf: report.document, encoding: .utf8)
        #expect(written.contains("M0 0 L40 40"), "\(written)")
    }

    @Test("Save As, creating from the old file's bytes, keeps a dangling connector's line")
    func saveAsKeepsLine() async throws {
        let directory = try Self.scratch()
        defer { try? FileManager.default.removeItem(at: directory) }
        let old = Data(Self.json.utf8)
        let url = directory.appendingPathComponent("copy.pen")
        try await PenFileTransaction.create(
            at: url, document: PenParser.parse(old), identity: nil, log: Self.log(in: directory),
            keepingLinesDrawnIn: old
        )
        let written = try String(contentsOf: url, encoding: .utf8)
        #expect(written.contains("M0 0 L40 40"), "\(written)")
    }

    @Test("Creating with no source bytes writes the unroutable connector with no line")
    func createWithoutBytesKeepsNothing() async throws {
        let directory = try Self.scratch()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("fresh.pen")
        try await PenFileTransaction.create(
            at: url, document: PenParser.parse(Data(Self.json.utf8)), identity: nil, log: Self.log(in: directory)
        )
        let written = try String(contentsOf: url, encoding: .utf8)
        #expect(!written.contains("M0 0 L40 40"), "\(written)")
    }
}
