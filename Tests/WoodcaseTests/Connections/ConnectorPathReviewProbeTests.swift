//
//  ConnectorPathReviewProbeTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Probes from the review of fd1c549 (connections stored as paths): what a write and a
/// read back must keep. The disabled ones reproduce findings filed for a fix.
struct ConnectorPathReviewProbeTests {
    private static let boxes = """
    {"id":"A","type":"rectangle","x":0,"y":0,"width":100,"height":50},
    {"id":"B","type":"rectangle","x":200,"y":0,"width":100,"height":50}
    """

    private static func document(_ children: String) throws -> PenDocument {
        let json = #"{"version":"\#(PenDocument.currentFormatVersion)","children":[\#(children)]}"#
        return try PenParser.parse(Data(json.utf8))
    }

    private static func roundTrip(_ document: PenDocument) throws -> PenDocument {
        try PenParser.parse(PenParser.encodeForFile(document))
    }

    private static func connection(_ extra: String) -> String {
        """
        {"id":"C","type":"connection","source":{"path":"A","anchor":"right"},
         "target":{"path":"B","anchor":"left"},"stroke":"#18181B"\(extra)}
        """
    }

    /// Whether a top-level connection with `extra` keys reads back, after a write, as the
    /// connection written, with the same revision and bytes.
    private static func expectStable(_ label: String, _ extra: String) throws {
        let original = try document(boxes + "," + connection(extra))
        let once = try roundTrip(original)
        let twice = try roundTrip(once)
        #expect(once.allPageChildren == original.allPageChildren, "\(label): first read-back differs")
        #expect(twice.allPageChildren == once.allPageChildren, "\(label): second read-back differs")
        #expect(EditableDocument(from: once).documentRevision == EditableDocument(from: original).documentRevision, "\(label)")
        #expect(try PenParser.encodeForFile(once) == PenParser.encodeForFile(original), "\(label): bytes")
    }

    @Test("A connection's stroke, style, metadata and shared keys survive a write and a read", arguments: [
        ("no metadata", ""),
        ("routing, typed", #","metadata":{"type":"woodcase","woodcase":{"routing":"elbow"}}"#),
        ("other namespace", #","metadata":{"type":"note","mine":{"k":1}}"#),
        ("opacity rotation enabled name", #","opacity":0.5,"rotation":30,"enabled":false,"name":"n""#),
        ("dash", #","metadata":{"type":"woodcase","woodcase":{"strokeDash":[4,2]}}"#),
        ("node extra", #","source2":1"#),
    ])
    func topLevelRoundTripIsStable(_ label: String, _ extra: String) throws {
        try Self.expectStable(label, extra)
    }

    @Test(
        "A connection's position, untyped metadata and path-named extras survive a write and a read",
        .disabled("96V4ix: reading a connector path drops x and y, types the metadata, and drops what a path claims"),
        arguments: [
            ("routing, untyped", #","metadata":{"woodcase":{"routing":"elbow"}}"#),
            ("type woodcase only", #","metadata":{"type":"woodcase"}"#),
            ("x and y", #","x":10,"y":20"#),
            ("effect", ##","effect":{"type":"shadow","shadowType":"outer","color":"#000000","offset":{"x":0,"y":2},"blur":4}"##),
        ]
    )
    func lossyRoundTrip(_ label: String, _ extra: String) throws {
        try Self.expectStable(label, extra)
    }

    @Test(
        "An app's second save of a file whose connection has x and y is not a file change",
        .disabled("96V4ix: the file's revision after a save is not the snapshot's, so the next save merges")
    )
    func secondSaveIsNotAFileChange() async throws {
        let fixture = try SaveFixture()
        defer { fixture.remove() }
        let url = fixture.directory.appendingPathComponent("conn.pen")
        let children = Self.boxes + "," + Self.connection(#","x":10,"y":20"#)
        let json = #"{"version":"\#(PenDocument.currentFormatVersion)","children":[\#(children)]}"#
        try Data(json.utf8).write(to: url)
        let session = try DocumentSession(
            document: PenParser.parse(contentsOf: url), author: Author(name: "ben", peerID: PeerID(rawValue: "peer-ben")),
            file: url, merger: .threeWay
        )
        let first = try session.submit(.local(LocalEdit(operations: [SaveFixture.rename("one", node: "A")])))
        let firstSnapshot = session.snapshot()
        #expect(try await PenFileTransaction.save(firstSnapshot, changes: [first], to: url, log: fixture.log) == .wrote)
        session.noteSynced(firstSnapshot)
        let second = try session.submit(.local(LocalEdit(operations: [SaveFixture.rename("two", node: "A")])))
        let outcome = try await PenFileTransaction.save(session.snapshot(), changes: [second], to: url, log: fixture.log)
        #expect(outcome == .wrote)
    }

    @Test(
        "Unknown keys in metadata.woodcase.connector survive a read and a write",
        .disabled("96V4ix: Ends keeps no keys beside source and target")
    )
    func unknownConnectorKeys() throws {
        let file = try Self.document(Self.boxes + #"""
        ,{"id":"C","type":"path","geometry":"M0 0 L100 0","stroke":"#18181B",
          "metadata":{"type":"woodcase","woodcase":{
            "connector":{"source":{"path":"A","anchor":"right"},"target":{"path":"B","anchor":"left"},"via":"later"}}}}
        """#)
        let written = try String(decoding: PenParser.encodeForFile(file), as: UTF8.self)
        #expect(written.contains("via"))
    }

    @Test(
        "A connection inside an instance's descendants is written as a path",
        .disabled("96V4ix: storingConnectorsAsPaths walks inline children only")
    )
    func connectionInOverride() throws {
        let document = try Self.document(Self.boxes + #"""
        ,{"id":"Comp","type":"frame","reusable":true,"x":0,"y":200,"width":100,"height":100,"layout":"none",
          "children":[{"id":"Slot","type":"frame","width":100,"height":100,"layout":"none"}]},
        {"id":"I","type":"ref","ref":"Comp","x":0,"y":400,
          "descendants":{"Slot":{"children":[\#(Self.connection(""))]}}}
        """#)
        let written = try String(decoding: PenParser.encodeForFile(document), as: UTF8.self)
        #expect(!written.contains(#""type": "connection""#))
    }

    @Test("A nested connection reads back as the connection written")
    func nested() throws {
        let original = try Self.document("""
        {"id":"F","type":"frame","x":0,"y":0,"width":400,"height":100,"layout":"none","children":[\(Self.boxes),
        \(Self.connection(""))]}
        """)
        let once = try Self.roundTrip(original)
        #expect(once.allPageChildren == original.allPageChildren)
        #expect(try PenParser.encodeForFile(once) == PenParser.encodeForFile(original))
    }

    @Test("connectors-routes-pen-saved.pen reads, writes and reads back equal, its revision kept")
    func penSavedFixtureIsStable() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/connectors-routes-pen-saved.pen")
        let read = try PenParser.parse(contentsOf: url)
        let again = try Self.roundTrip(read)
        #expect(again == read)
        #expect(EditableDocument(from: again).documentRevision == EditableDocument(from: read).documentRevision)
    }

    @Test("A dash and an opacity a Pen user gave the connector path are kept across a read and a write")
    func penDashKept() throws {
        let file = try Self.document(Self.boxes + #"""
        ,{"id":"C","type":"path","geometry":"M0 0 L100 0","x":100,"y":25,"width":100,"height":0,
          "stroke":"#18181B","strokeWidth":2,"strokeDash":[4,2],"opacity":0.5,
          "metadata":{"type":"woodcase","woodcase":{
            "connector":{"source":{"path":"A","anchor":"right"},"target":{"path":"B","anchor":"left"}}}}}
        """#)
        let data = try PenParser.encodeForFile(file)
        let text = String(decoding: data, as: UTF8.self)
        #expect(text.contains(#""strokeDash": ["#))
        #expect(text.contains(#""opacity": 0.5"#))
        #expect(try PenParser.parse(data) == file)
    }

    @Test("Each page's connection is routed on its own page")
    func multiPage() throws {
        let json = """
        {"version":"\(PenDocument.currentFormatVersion)","children":[
         {"type":"page","id":"p1","name":"One","children":[\(Self.boxes),\(Self.connection(""))]},
         {"type":"page","id":"p2","name":"Two","children":[
          {"id":"A2","type":"rectangle","x":0,"y":500,"width":100,"height":50},
          {"id":"B2","type":"rectangle","x":200,"y":500,"width":100,"height":50},
          {"id":"C2","type":"connection","source":{"path":"A2","anchor":"right"},
           "target":{"path":"B2","anchor":"left"},"stroke":"#18181B"}]}]}
        """
        let document = try PenParser.parse(Data(json.utf8))
        let data = try PenParser.encodeForFile(document)
        let text = String(decoding: data, as: UTF8.self)
        #expect(text.contains(#""y": 525"#))
        #expect(text.contains(#""y": 25"#))
        #expect(try PenParser.parse(data) == document)
    }
}
