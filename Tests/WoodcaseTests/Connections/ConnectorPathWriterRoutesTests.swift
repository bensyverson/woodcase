//
//  ConnectorPathWriterRoutesTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Who routes a whole-document encode: a writer that knows the file routes through its
/// libraries, and a reader that needs no geometry — the asset scan — routes nothing.
struct ConnectorPathWriterRoutesTests {
    /// `app.pen` and its library copied, with a connection into two imported instances.
    private static func appWithConnection() throws -> URL {
        let directory = try PenFileTransactionLibrariesTests.copy(["app.pen", "kit.lib.pen"])
        let url = directory.appendingPathComponent("app.pen")
        var root = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        var children = try #require(root["children"] as? [[String: Any]])
        children.append([
            "id": "Cnn01", "type": "connection", "stroke": "#000000",
            "source": ["path": "Ins01/K:Txt01", "anchor": "right"],
            "target": ["path": "Ins02/K:Cc001/K:Txt01", "anchor": "right"],
        ])
        root["children"] = children
        try JSONSerialization.data(withJSONObject: root).write(to: url)
        return url
    }

    /// The written connector's object.
    private static func connector(in data: Data) throws -> [String: Any] {
        let root = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var pending = [root]
        while let object = pending.popLast() {
            if object["id"] as? String == "Cnn01" {
                return object
            }
            pending += (object["children"] as? [[String: Any]]) ?? []
        }
        Issue.record("no connector was written")
        throw CancellationError()
    }

    @Test("Routes settled for a file go through its libraries, so an end in an imported instance is routed")
    func settlingAtURL() throws {
        let url = try Self.appWithConnection()
        let document = try PenParser.parse(contentsOf: url)
        #expect(PenConnectorRoutes.settling(document)["Cnn01"] == nil)
        #expect(PenConnectorRoutes.settling(document, at: url)["Cnn01"] != nil)
    }

    @Test("Migrating a file routes its connections through the file's libraries")
    func migrationRoutesThroughLibraries() throws {
        let url = try Self.appWithConnection()
        let migrated = try PenFileMigrator.migrate(Data(contentsOf: url), from: url)
        #expect(try Self.connector(in: migrated.data)["geometry"] as? String != nil)
    }

    @Test("Creating a file routes its connections through the libraries beside it")
    func createRoutesThroughLibraries() async throws {
        let url = try Self.appWithConnection()
        let document = try PenParser.parse(contentsOf: url)
        let copy = url.deletingLastPathComponent().appendingPathComponent("copy.pen")
        _ = try await PenFileTransaction.create(at: copy, document: document, identity: nil)
        #expect(try Self.connector(in: Data(contentsOf: copy))["geometry"] as? String != nil)
    }

    @Test("The asset scan encodes a document without routing its connections")
    func assetScanDoesNotRoute() throws {
        let json = """
        {"version":"\(PenDocument.currentFormatVersion)","children":[
         {"id":"A","type":"rectangle","x":0,"y":0,"width":100,"height":50},
         {"id":"B","type":"rectangle","x":200,"y":0,"width":100,"height":50},
         {"id":"Cnn01","type":"connection","source":{"path":"A","anchor":"right"},
          "target":{"path":"B","anchor":"left"},"stroke":"#18181B"}]}
        """
        let document = try PenParser.parse(Data(json.utf8))
        let scanned = try JSONEncoder().encode(PenAssetReferences.scanned(document))
        #expect(try Self.connector(in: scanned)["geometry"] == nil)
    }
}
