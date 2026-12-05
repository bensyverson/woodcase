//
//  ConnectorPathFidelityTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// What a connector path keeps across a read and a write beyond its ends and stroke: the
/// styling a Pen user gave it, a connection's keys a path would claim, unknown connector
/// keys, and a connection an instance override holds.
struct ConnectorPathFidelityTests {
    private static let boxes = """
    {"id":"A","type":"rectangle","x":0,"y":0,"width":100,"height":50},
    {"id":"B","type":"rectangle","x":200,"y":0,"width":100,"height":50}
    """

    private static let ends = #"{"source":{"path":"A","anchor":"right"},"target":{"path":"B","anchor":"left"}}"#

    private static func document(_ children: String) throws -> PenDocument {
        let json = #"{"version":"\#(PenDocument.currentFormatVersion)","children":[\#(children)]}"#
        return try PenParser.parse(Data(json.utf8))
    }

    /// The written file's node with `id`, at any depth of the tree, as JSON.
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

    private static func node(_ id: String, in document: PenDocument) throws -> PenNode {
        try #require(document.allPageChildren.first { $0.id == id })
    }

    @Test("A shadow, fill and fill rule a Pen user gave a connector path are kept on the path across a read and a write")
    func penStylingKept() throws {
        let file = try Self.document(Self.boxes + ##"""
        ,{"id":"C","type":"path","geometry":"M0 0 L100 0","x":100,"y":25,"width":100,"height":0,
          "stroke":"#18181B","fill":"#FF000080","fillRule":"evenodd",
          "effect":{"type":"shadow","shadowType":"outer","color":"#000000","offset":{"x":0,"y":2},"blur":4},
          "metadata":{"type":"woodcase","woodcase":{"connector":\##(Self.ends)}}}
        """##)
        let data = try PenParser.encodeForFile(file)
        let path = try Self.written("C", in: data)
        #expect(path["fill"] as? String == "#FF000080")
        #expect(path["fillRule"] as? String == "evenodd")
        #expect(path["effect"] != nil)
        #expect(try PenParser.parse(data) == file)
    }

    @Test("A connection's size and geometry keys are kept inside metadata.woodcase.connector, not on the path")
    func routeKeysKeptInConnector() throws {
        let original = try Self.document(Self.boxes + #"""
        ,{"id":"C","type":"connection","source":{"path":"A","anchor":"right"},
          "target":{"path":"B","anchor":"left"},"stroke":"#18181B","width":5,"geometry":"M9 9"}
        """#)
        let data = try PenParser.encodeForFile(original)
        let path = try Self.written("C", in: data)
        #expect(path["geometry"] as? String == "M0 0 L100 0")
        let metadata = try #require(path["metadata"] as? [String: Any])
        let connector = try #require((metadata["woodcase"] as? [String: Any])?["connector"] as? [String: Any])
        let kept = try #require(connector["extras"] as? [String: Any])
        #expect(kept["width"] as? Int == 5)
        #expect(kept["geometry"] as? String == "M9 9")
        let reread = try PenParser.parse(data)
        #expect(reread == original)
        #expect(try PenParser.encodeForFile(reread) == data)
    }

    @Test("An agent's connection decodes with no position and Woodcase's bare metadata type normalized")
    func authoredNormalized() throws {
        let json = #"""
        {"id":"C","type":"connection","source":{"path":"A","anchor":"right"},
         "target":{"path":"B","anchor":"left"},"x":10,"y":20,"metadata":{"type":"woodcase"}}
        """#
        let decoder = JSONDecoder()
        decoder.userInfo[PenDecodingMode.userInfoKey] = PenDecodingMode.authoring
        let node = try decoder.decode(PenNode.self, from: Data(json.utf8))
        #expect(node.common.x == nil)
        #expect(node.common.y == nil)
        #expect(node.common.metadata == nil)
    }

    @Test("Unknown connector keys stay in the connection's metadata, and a write and a read give them back")
    func unknownConnectorKeysInModel() throws {
        let file = try Self.document(Self.boxes + #"""
        ,{"id":"C","type":"path","geometry":"M0 0 L100 0","stroke":"#18181B",
          "metadata":{"type":"woodcase","woodcase":{"connector":{"source":{"path":"A","anchor":"right"},
            "target":{"path":"B","anchor":"left"},"via":"later"}}}}
        """#)
        let node = try Self.node("C", in: file)
        #expect(node.common.metadata?[woodcase: .connector] == .dictionary(["via": .string("later")]))
        let reread = try PenParser.parse(PenParser.encodeForFile(file))
        #expect(reread == file)
    }

    @Test("A connection an instance override holds is written as a path and reads back as the override written")
    func overrideConnectionRoundTrips() throws {
        let original = try Self.document(Self.boxes + #"""
        ,{"id":"Comp","type":"frame","reusable":true,"x":0,"y":200,"width":100,"height":100,"layout":"none",
          "children":[{"id":"Slot","type":"frame","width":100,"height":100,"layout":"none"}]},
        {"id":"I","type":"ref","ref":"Comp","x":0,"y":400,
          "descendants":{"Slot":{"children":[{"id":"C","type":"connection","x":4,
            "source":{"path":"A","anchor":"right"},"target":{"path":"B","anchor":"left"},"stroke":"#18181B"}]}}}
        """#)
        let data = try PenParser.encodeForFile(original)
        #expect(!String(decoding: data, as: UTF8.self).contains(#""type": "connection""#))
        let once = try PenParser.parse(data)
        #expect(once == original)
        #expect(EditableDocument(from: once).documentRevision == EditableDocument(from: original).documentRevision)
    }
}
