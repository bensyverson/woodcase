//
//  ConnectorPathKeptLineTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
import Woodcase

/// A connector path Woodcase cannot route — an end names no node, or it sits below the
/// top level — is written with the line its file last drew, so a line Pen shows is not
/// erased; a routable one is routed over.
struct ConnectorPathKeptLineTests {
    private static let boxes = """
    {"id":"A","type":"rectangle","x":0,"y":0,"width":100,"height":50},
    {"id":"B","type":"rectangle","x":200,"y":0,"width":100,"height":50}
    """

    /// A connector path drawn along a stale line, its target named `target`.
    private static func connectorPath(id: String = "C", target: String) -> String {
        """
        {"id":"\(id)","type":"path","geometry":"M0 0 L40 40","x":7,"y":9,"width":40,"height":40,
         "stroke":"#18181B","metadata":{"type":"woodcase","woodcase":{"connector":
          {"source":{"path":"A","anchor":"right"},"target":{"path":"\(target)","anchor":"left"}}}}}
        """
    }

    private static func file(_ children: String) -> Data {
        Data(#"{"version":"\#(PenDocument.currentFormatVersion)","children":[\#(children)]}"#.utf8)
    }

    /// The written node with `id`, at any depth of the tree, as JSON.
    private static func written(_ id: String, in data: Data) throws -> [String: Any] {
        let root = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var pending = [root]
        while let object = pending.popLast() {
            if object["id"] as? String == id, object["type"] != nil {
                return object
            }
            pending += (object["children"] as? [[String: Any]]) ?? []
        }
        Issue.record("no node \(id) was written")
        throw CancellationError()
    }

    private static func expectKept(_ path: [String: Any]) {
        #expect(path["geometry"] as? String == "M0 0 L40 40")
        #expect(path["x"] as? Double == 7)
        #expect(path["y"] as? Double == 9)
        #expect(path["width"] as? Double == 40)
    }

    private static func temporaryFile(_ data: Data) throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("kept-line-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("doc.pen")
        try data.write(to: url)
        return url
    }

    @Test("An unroutable connector is written with the line its file drew, and reads back as the connection read")
    func danglingKeepsLine() throws {
        let data = Self.file(Self.boxes + "," + Self.connectorPath(target: "Gone"))
        let document = try PenParser.parse(data)
        let routes = PenConnectorRoutes.settling(document).keepingLines(drawnIn: data, for: document)
        let written = try PenParser.encodeForFile(document, connectorRoutes: routes)
        try Self.expectKept(Self.written("C", in: written))
        #expect(try PenParser.parse(written) == document)
    }

    @Test("Beside a kept line, a routable connector is routed over, whatever line its file drew")
    func routableIsRouted() throws {
        let data = Self.file(
            Self.boxes + "," + Self.connectorPath(id: "Live", target: "B") + "," + Self.connectorPath(target: "Gone")
        )
        let document = try PenParser.parse(data)
        let routes = PenConnectorRoutes.settling(document).keepingLines(drawnIn: data, for: document)
        let written = try PenParser.encodeForFile(document, connectorRoutes: routes)
        #expect(try Self.written("Live", in: written)["geometry"] as? String == "M0 0 L100 0")
        try Self.expectKept(Self.written("C", in: written))
    }

    @Test("A connector below the top level keeps the line its file drew")
    func nestedKeepsLine() throws {
        let data = Self.file(Self.boxes + #"""
        ,{"id":"F","type":"frame","x":0,"y":100,"width":300,"height":100,"layout":"none","children":[\#(Self
            .connectorPath(target: "B"))]}
        """#)
        let document = try PenParser.parse(data)
        let routes = PenConnectorRoutes.settling(document).keepingLines(drawnIn: data, for: document)
        try Self.expectKept(Self.written("C", in: PenParser.encodeForFile(document, connectorRoutes: routes)))
    }

    @Test("A CLI edit of a file with a dangling connector keeps its line, and a no-op leaves the file alone")
    func transactionKeepsLine() async throws {
        let url = try Self.temporaryFile(Self.file(Self.boxes + "," + Self.connectorPath(target: "Gone")))
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let log = ActivityLog(home: url.deletingLastPathComponent().appendingPathComponent("home"))

        let noOp = try await PenFileTransaction.run(at: url, identity: nil, log: log) { _, _ in }
        #expect(noOp.commit == .unchanged)

        let edit = try await PenFileTransaction.run(at: url, identity: nil, log: log) { document, _ in
            var common = try #require(document.nodes["A"]).common
            common.name = "renamed"
            try document.apply(.updateCommon(EditOperation.UpdateCommon(nodeID: "A", common: common)))
        }
        #expect(edit.commit == .wrote)
        try Self.expectKept(Self.written("C", in: Data(contentsOf: url)))
    }

    @Test("An app's save of a file with a dangling connector keeps its line")
    func saveKeepsLine() async throws {
        let url = try Self.temporaryFile(Self.file(Self.boxes + "," + Self.connectorPath(target: "Gone")))
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let session = try DocumentSession(
            document: PenParser.parse(contentsOf: url), author: Author(name: "ben", peerID: PeerID(rawValue: "peer-ben")),
            file: url, merger: .threeWay
        )
        let rename = EditOperation.setProperties(
            EditOperation.SetProperties(nodeID: "A", properties: ["common.name": .string("renamed")])
        )
        let change = try session.submit(.local(LocalEdit(operations: [rename])))
        let log = ActivityLog(home: url.deletingLastPathComponent().appendingPathComponent("home"))
        #expect(try await PenFileTransaction.save(session.snapshot(), changes: [change], to: url, log: log) == .wrote)
        try Self.expectKept(Self.written("C", in: Data(contentsOf: url)))
    }

    @Test("Migrating a file keeps a dangling connector's line")
    func migrationKeepsLine() throws {
        let data = Self.file(Self.boxes + "," + Self.connectorPath(target: "Gone"))
        try Self.expectKept(Self.written("C", in: PenFileMigrator.migrate(data).data))
    }
}
