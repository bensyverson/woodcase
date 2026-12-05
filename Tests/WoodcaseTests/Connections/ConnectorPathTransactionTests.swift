//
//  ConnectorPathTransactionTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
import Woodcase

/// A transaction routes the connections it writes through its open document, so an end
/// inside an instance of an imported component is found and the stored path has geometry.
struct ConnectorPathTransactionTests {
    @Test("A write routes a connection into an imported instance through the file's libraries")
    func routesThroughLibraries() async throws {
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

        _ = try await PenFileTransaction.run(at: url) { document in
            var common = try #require(document.nodes["Art01"]).common
            common.name = "renamed"
            try document.apply(.updateCommon(EditOperation.UpdateCommon(nodeID: "Art01", common: common)))
        }

        let written = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        var pending = [written]
        var connector: [String: Any]?
        while let object = pending.popLast() {
            if object["id"] as? String == "Cnn01" {
                connector = object
            }
            pending += (object["children"] as? [[String: Any]]) ?? []
        }
        let path = try #require(connector)
        #expect(path["type"] as? String == "path")
        #expect(path["geometry"] as? String != nil)
    }

    @Test("An app's save routes a connection into an imported instance through the file's libraries, as the CLI does")
    func appSaveRoutesThroughLibraries() async throws {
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
        let session = try DocumentSession(
            document: PenParser.parse(contentsOf: url), author: Author(name: "ben", peerID: PeerID(rawValue: "peer-ben")),
            file: url, merger: .threeWay
        )
        let rename = EditOperation.setProperties(
            EditOperation.SetProperties(nodeID: "Art01", properties: ["common.name": .string("renamed")])
        )
        let change = try session.submit(.local(LocalEdit(operations: [rename])))
        let log = ActivityLog(home: directory.appendingPathComponent("home"))

        #expect(try await PenFileTransaction.save(session.snapshot(), changes: [change], to: url, log: log) == .wrote)

        let written = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        var pending = [written]
        var connector: [String: Any]?
        while let object = pending.popLast() {
            if object["id"] as? String == "Cnn01" {
                connector = object
            }
            pending += (object["children"] as? [[String: Any]]) ?? []
        }
        let path = try #require(connector)
        #expect(path["type"] as? String == "path")
        #expect(path["geometry"] as? String != nil)
    }
}
