//
//  RetypeConcurrentWriteTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A property write concurrent with retypes survives every type that cannot hold it, so
/// replicas agree whatever order they hear of the write and the retypes in.
@MainActor
struct RetypeConcurrentWriteTests {
    private static let source = #"""
    {"version":"2.26","children":[
     {"type":"frame","id":"comp1","reusable":true,"width":10,"height":10,"children":[
      {"type":"rectangle","id":"part1","width":1,"height":1}]},
     {"type":"ref","id":"ref01","ref":"comp1"},
     {"type":"rectangle","id":"rec01","width":1,"height":1}]}
    """#

    private static func replica(_ name: String) throws -> EditableDocument {
        try EditableDocument(from: PenParser.parse(Data(source.utf8)), peerID: PeerID(rawValue: name))
    }

    private static func bytes(_ document: EditableDocument) throws -> String {
        try #require(String(data: PenParser.encodeForFile(document.materialize()), encoding: .utf8))
    }

    private static func retype(_ nodeID: String, _ kind: PenNode.Kind) -> EditOperation {
        .updateKind(.init(nodeID: nodeID, kind: kind))
    }

    /// A retype of the rectangle to a group, and one back, as two broadcasts.
    private static func awayAndBack(_ retyper: EditableDocument) throws -> (away: [CRDTOperation], back: [CRDTOperation]) {
        let away = try retyper.applyLocal(retype("rec01", .group(PenNode.GroupData())))
        let back = try retyper.applyLocal(retype("rec01", .rectangle(PenNode.RectangleData(width: .fixed(5)))))
        return (away, back)
    }

    /// Writes of the rectangle's width, the last later in Lamport time than both retypes.
    private static func widths(_ writer: EditableDocument) throws -> [CRDTOperation] {
        try (2 ... 30).flatMap { width in
            try writer.applyLocal(.setProperties(.init(nodeID: "rec01", properties: ["kind.width": .int(width)])))
        }
    }

    /// The rectangle's width, the property every writer here writes last.
    private static func width(in document: EditableDocument) -> PenSizing? {
        guard case let .rectangle(data) = document.nodes["rec01"]?.kind else { return nil }
        return data.width
    }

    @Test("A property write survives a peer's retype away and back, in either delivery order")
    func writeThroughRetypes() throws {
        let retyper = try Self.replica("peerA")
        let writer = try Self.replica("peerB")
        let early = try Self.replica("peerC")
        let late = try Self.replica("peerD")
        let retypes = try Self.awayAndBack(retyper)
        let write = try Self.widths(writer)

        early.applyRemote(write)
        early.applyRemote(retypes.away + retypes.back)
        late.applyRemote(retypes.away + retypes.back)
        late.applyRemote(write)
        retyper.applyRemote(write)
        writer.applyRemote(retypes.away + retypes.back)

        for document in [early, retyper, writer] {
            #expect(try Self.bytes(document) == Self.bytes(late))
        }
        #expect(Self.width(in: late) == .fixed(30))
    }

    @Test("A write that arrives while the node cannot hold it applies when the type comes back")
    func writeBetweenRetypes() throws {
        let retyper = try Self.replica("peerA")
        let writer = try Self.replica("peerB")
        let between = try Self.replica("peerC")
        let late = try Self.replica("peerD")
        let retypes = try Self.awayAndBack(retyper)
        let write = try Self.widths(writer)

        between.applyRemote(retypes.away)
        between.applyRemote(write)
        between.applyRemote(retypes.back)
        late.applyRemote(retypes.away + retypes.back)
        late.applyRemote(write)

        #expect(try Self.bytes(between) == Self.bytes(late))
        #expect(Self.width(in: between) == .fixed(30))
    }

    @Test("A write kept by a live node survives a state transfer")
    func keptThroughAStateTransfer() throws {
        let retyper = try Self.replica("peerA")
        let writer = try Self.replica("peerB")
        let retypes = try Self.awayAndBack(retyper)
        let write = try Self.widths(writer)
        let donor = try Self.replica("peerC")
        donor.applyRemote(retypes.away)
        donor.applyRemote(write)

        let transfer = try #require(donor.stateTransfer())
        let decoded = try JSONDecoder().decode(CRDTStateTransfer.self, from: JSONEncoder().encode(transfer))
        let joined = try EditableDocument(joining: decoded, peerID: PeerID(rawValue: "peerD"))
        joined.applyRemote(retypes.back)
        writer.applyRemote(retypes.away + retypes.back)

        #expect(try Self.bytes(joined) == Self.bytes(writer))
        #expect(Self.width(in: joined) == .fixed(30))
    }

    @Test("An override written to an instance survives a retype away and back")
    func overrideThroughRetypes() throws {
        let retyper = try Self.replica("peerA")
        let writer = try Self.replica("peerB")
        let early = try Self.replica("peerC")
        let late = try Self.replica("peerD")
        let away = try retyper.applyLocal(Self.retype("ref01", .group(PenNode.GroupData())))
        let back = try retyper.applyLocal(Self.retype("ref01", .ref(PenNode.RefData(ref: "comp1"))))
        var write: [CRDTOperation] = []
        for width in 2 ... 30 {
            write += try writer.applyLocal(.overrideDescendant(.init(
                refNodeID: "ref01", descendantID: "part1", properties: ["width": .int(width)]
            )))
        }

        early.applyRemote(write)
        early.applyRemote(away + back)
        late.applyRemote(away)
        late.applyRemote(write)
        late.applyRemote(back)
        writer.applyRemote(away + back)

        #expect(try Self.bytes(early) == Self.bytes(late))
        #expect(try Self.bytes(writer) == Self.bytes(late))
        guard case let .ref(data) = late.nodes["ref01"]?.kind else {
            Issue.record("ref01 is no ref")
            return
        }
        #expect(data.descendants?["part1"]?.properties["width"] == .int(30))
    }
}
