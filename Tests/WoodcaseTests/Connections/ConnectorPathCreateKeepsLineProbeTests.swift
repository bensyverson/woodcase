//
//  ConnectorPathCreateKeepsLineProbeTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
import Woodcase

/// Review probe (fidelity review of 5e0bcff): a conversion that makes a new file from an
/// old one must keep the line the old one drew for a connector it cannot route.
struct ConnectorPathCreateKeepsLineProbeTests {
    @Test(
        "Converting a file to a bundle keeps a dangling connector's line",
        .disabled("sSZWEc: create, convert, export and Save As are given no bytes to keep lines from")
    )
    func convertKeepsLine() async throws {
        let json = ##"""
        {"version":"\##(PenDocument.currentFormatVersion)","children":[
        {"id":"A","type":"rectangle","x":0,"y":0,"width":100,"height":50},
        {"id":"C","type":"path","geometry":"M0 0 L40 40","x":7,"y":9,"width":40,"height":40,"stroke":"#18181B",
         "metadata":{"type":"woodcase","woodcase":{"connector":{"source":{"path":"A","anchor":"right"},"target":{"path":"Gone","anchor":"left"}}}}}]}
        """##
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("probe-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("doc.pen")
        try Data(json.utf8).write(to: url)
        let bundle = directory.appendingPathComponent("doc.umbra")
        let report = try await PenBundle.convert(url, to: bundle, identity: nil)
        let written = try String(contentsOf: report.document, encoding: .utf8)
        #expect(written.contains("M0 0 L40 40"), "\(written)")
    }
}
