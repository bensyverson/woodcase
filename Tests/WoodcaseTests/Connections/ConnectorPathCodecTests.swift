//
//  ConnectorPathCodecTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
import Woodcase

/// A connection is stored as a `path` Pen keeps: a file writes each one as a path whose
/// geometry is its route and whose `metadata.woodcase.connector` holds its two ends, and
/// reads that path back as the connection. A legacy `connection` node still reads, and is
/// written as a path.
struct ConnectorPathCodecTests {
    // MARK: - Helpers

    private static let boxes = """
    {"id":"A","type":"rectangle","x":0,"y":0,"width":100,"height":50},
    {"id":"B","type":"rectangle","x":200,"y":0,"width":100,"height":50}
    """

    private static func document(_ children: String) throws -> PenDocument {
        let json = #"{"version":"\#(PenDocument.currentFormatVersion)","children":[\#(children)]}"#
        return try PenParser.parse(Data(json.utf8))
    }

    private static let legacy = """
    {"id":"C","type":"connection","name":"a-to-b",
     "source":{"path":"A","anchor":"right"},"target":{"path":"B","anchor":"left"},
     "stroke":"#18181B","strokeWidth":2}
    """

    /// The written file's node with `id`, at any depth, as JSON.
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

    private static func connection(_ node: PenNode) throws -> PenNode.ConnectionData {
        guard case let .connection(data) = node.kind else {
            Issue.record("\(node.id) is not a connection")
            throw CancellationError()
        }
        return data
    }

    private static let straight = PenConnectorRoutes([
        "C": PenNode.ConnectionData.Route(points: [PenPoint(x: 100, y: 25), PenPoint(x: 200, y: 25)]),
    ])

    // MARK: - Reading

    @Test("A path carrying metadata.woodcase.connector reads as a connection, its stroke and style kept")
    func readsConnectorPath() throws {
        let document = try Self.document(Self.boxes + #"""
        ,{"id":"C","type":"path","name":"a-to-b","x":100,"y":18,"width":97.76,"height":14,
          "geometry":"M0 7 L97.76 7","stroke":"#18181B","strokeWidth":2,"strokeLinejoin":"round",
          "metadata":{"type":"woodcase","woodcase":{"routing":"elbow","endArrowhead":"triangle",
            "connector":{"source":{"path":"A","anchor":"right"},"target":{"path":"B","anchor":"left"}}}}}
        """#)
        let node = try Self.node("C", in: document)
        let data = try Self.connection(node)
        #expect(data.source == PenNode.ConnectionData.Endpoint(path: "A", anchor: .right))
        #expect(data.target == PenNode.ConnectionData.Endpoint(path: "B", anchor: .left))
        #expect(data.strokeWidth == .uniform(.literal(2)))
        #expect(data.strokeLinejoin == .round)
        #expect(node.common.name == "a-to-b")
        #expect(node.connectionStyle == PenNode.ConnectionData.Style(routing: .elbow, startArrowhead: .none, endArrowhead: .triangle))
        // The route's box is derived, and the ends live in the payload, not the metadata.
        #expect(node.common.x == nil)
        #expect(node.common.y == nil)
        #expect(node.common.metadata?[woodcase: .connector] == nil)
        #expect(node.extras.isEmpty)
    }

    @Test("An end's own extra keys in the metadata are kept on the endpoint")
    func readsEndpointExtras() throws {
        let document = try Self.document(Self.boxes + #"""
        ,{"id":"C","type":"path","geometry":"M0 0 L100 0",
          "metadata":{"type":"woodcase","woodcase":{
            "connector":{"source":{"path":"A","anchor":"right","note":"kept"},"target":{"path":"B","anchor":"left"}}}}}
        """#)
        let data = try Self.connection(Self.node("C", in: document))
        #expect(data.source.extras.isEmpty == false)
    }

    @Test("From a file, a path whose connector key lacks an end or names an unknown anchor stays a path; authored, it is refused")
    func malformedConnectorKey() throws {
        for connector in [
            #"{"source":{"path":"A","anchor":"right"}}"#,
            #"{"source":{"path":"A","anchor":"middle"},"target":{"path":"B","anchor":"left"}}"#,
        ] {
            let json = #"""
            {"id":"C","type":"path","geometry":"M0 0 L100 0",
             "metadata":{"type":"woodcase","woodcase":{"connector":\#(connector)}}}
            """#
            let node = try JSONDecoder().decode(PenNode.self, from: Data(json.utf8))
            guard case .path = node.kind else {
                Issue.record("\(connector) did not stay a path")
                continue
            }
            let decoder = JSONDecoder()
            decoder.userInfo[PenDecodingMode.userInfoKey] = PenDecodingMode.authoring
            #expect(throws: DecodingError.self) {
                _ = try decoder.decode(PenNode.self, from: Data(json.utf8))
            }
        }
    }

    // MARK: - Writing

    @Test("A connection is written as a path: its route as geometry in its own frame, its ends in metadata")
    func writesPath() throws {
        let document = try Self.document(Self.boxes + "," + Self.legacy)
        let data = try PenParser.encodeForFile(document, connectorRoutes: Self.straight)
        let path = try Self.written("C", in: data)
        #expect(path["type"] as? String == "path")
        #expect(path["name"] as? String == "a-to-b")
        #expect(path["x"] as? Double == 100)
        #expect(path["y"] as? Double == 25)
        #expect(path["width"] as? Double == 100)
        #expect(path["height"] as? Double == 0)
        #expect(path["geometry"] as? String == "M0 0 L100 0")
        #expect(path["stroke"] as? String == "#18181B")
        #expect(path["strokeWidth"] as? Double == 2)
        #expect(path["fill"] == nil)
        let metadata = try #require(path["metadata"] as? [String: Any])
        let woodcase = try #require(metadata["woodcase"] as? [String: Any])
        let connector = try #require(woodcase["connector"] as? [String: Any])
        let source = try #require(connector["source"] as? [String: Any])
        let target = try #require(connector["target"] as? [String: Any])
        #expect(source["path"] as? String == "A")
        #expect(source["anchor"] as? String == "right")
        #expect(target["path"] as? String == "B")
        #expect(target["anchor"] as? String == "left")
        #expect(!String(decoding: data, as: UTF8.self).contains(#""connection""#))
    }

    @Test("A connection written as a path reads back as an equal connection")
    func roundTrips() throws {
        let document = try Self.document(Self.boxes + "," + Self.legacy)
        let original = try Self.node("C", in: document)
        let data = try PenParser.encodeForFile(document, connectorRoutes: Self.straight)
        #expect(try Self.written("C", in: data)["type"] as? String == "path")
        #expect(try Self.node("C", in: PenParser.parse(data)) == original)
    }

    @Test("An end arrowhead is an open chevron in the path, the line cut back to its tip")
    func writesChevron() throws {
        let styled = """
        {"id":"C","type":"connection",
         "source":{"path":"A","anchor":"right"},"target":{"path":"B","anchor":"left"},
         "stroke":"#18181B","strokeWidth":2,
         "metadata":{"type":"woodcase","woodcase":{"endArrowhead":"triangle"}}}
        """
        let document = try Self.document(Self.boxes + "," + styled)
        let path = try Self.written("C", in: PenParser.encodeForFile(document, connectorRoutes: Self.straight))
        #expect(path["geometry"] as? String == "M0 7 L97.76 7 M83.76 14 L97.76 7 L83.76 0")
        #expect(path["x"] as? Double == 100)
        #expect(path["y"] as? Double == 18)
        #expect(path["width"] as? Double == 97.76)
        #expect(path["height"] as? Double == 14)
        #expect(path["fill"] == nil)
    }

    @Test("A circle arrowhead is a stroked circle in the path")
    func writesCircle() throws {
        let styled = """
        {"id":"C","type":"connection",
         "source":{"path":"A","anchor":"right"},"target":{"path":"B","anchor":"left"},
         "stroke":"#18181B","strokeWidth":2,
         "metadata":{"type":"woodcase","woodcase":{"startArrowhead":"circle"}}}
        """
        let document = try Self.document(Self.boxes + "," + styled)
        let path = try Self.written("C", in: PenParser.encodeForFile(document, connectorRoutes: Self.straight))
        // Radius 1.5 × 2 + 3 = 6, centered 6 in from the source anchor; the line starts at its edge.
        let geometry = try #require(path["geometry"] as? String)
        #expect(geometry.hasPrefix("M12 6 L100 6 M12 6 C"))
        #expect(path["x"] as? Double == 100)
        #expect(path["y"] as? Double == 19)
        #expect(path["height"] as? Double == 12)
        #expect(path["fill"] == nil)
    }

    @Test("With no routes handed over, the writer lays the document out and routes it itself")
    func routesItself() throws {
        let document = try Self.document(Self.boxes + "," + Self.legacy)
        let path = try Self.written("C", in: PenParser.encodeForFile(document))
        #expect(path["geometry"] as? String == "M0 0 L100 0")
        #expect(path["x"] as? Double == 100)
        #expect(path["y"] as? Double == 25)
    }

    @Test("A connection whose end names no node is still written, with no geometry, and reads back equal")
    func danglingKept() throws {
        let dangling = """
        {"id":"C","type":"connection",
         "source":{"path":"A","anchor":"right"},"target":{"path":"Gone","anchor":"left"},"stroke":"#18181B"}
        """
        let document = try Self.document(Self.boxes + "," + dangling)
        let data = try PenParser.encodeForFile(document)
        let path = try Self.written("C", in: data)
        #expect(path["type"] as? String == "path")
        #expect(path["geometry"] == nil)
        #expect(try Self.node("C", in: PenParser.parse(data)) == Self.node("C", in: document))
    }

    @Test("Routes from a laid-out document are each top-level connection's route on its page")
    func routesFromLayout() throws {
        let document = try Self.document(Self.boxes + "," + Self.legacy)
        let resolved = PenVariableResolver.resolve(PenRefExpander.expand(document))
        let routes = PenConnectorRoutes(document: resolved, layoutRects: PenLayoutEngine.layout(resolved))
        #expect(routes == Self.straight)
    }

    // MARK: - The fixtures

    private static let fixtures = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("Fixtures")

    @Test("Every legacy connection of connectors-routes.pen is written as a path and reads back equal")
    func legacyFixtureMigrates() throws {
        let document = try PenParser.parse(contentsOf: Self.fixtures.appendingPathComponent("connectors-routes.pen"))
        let data = try PenParser.encodeForFile(document)
        let reread = try PenParser.parse(data)
        for id in ["Plain", "Step", "Around", "Nested"] {
            #expect(try Self.written(id, in: data)["type"] as? String == "path")
            #expect(try Self.node(id, in: reread) == Self.node(id, in: document))
        }
    }

    @Test("A file pen 0.3.22 saved keeps every connector path, and they read back as the connections written")
    func penSavedFixture() throws {
        let original = try PenParser.parse(contentsOf: Self.fixtures.appendingPathComponent("connectors-routes.pen"))
        let saved = try PenParser.parse(contentsOf: Self.fixtures.appendingPathComponent("connectors-routes-pen-saved.pen"))
        for id in ["Plain", "Step", "Around", "Nested"] {
            let node = try Self.node(id, in: saved)
            #expect(try Self.connection(node) == Self.connection(Self.node(id, in: original)))
            #expect(try node.connectionStyle == (Self.node(id, in: original)).connectionStyle)
            #expect(try node.common.name == (Self.node(id, in: original)).common.name)
        }
    }
}
