//
//  StoredDashReviewProbeTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Red probes for what a review of instance root dashes and the stored form of a dash
/// found and left open. Each is disabled until its fix lands.
@MainActor
struct StoredDashReviewProbeTests {
    private static let component = ##"""
    {"type":"frame","id":"Cmp01","name":"Card","reusable":true,"width":100,"height":100,"stroke":"#000000","strokeWidth":2,"strokeDash":[8,4],
     "children":[{"type":"rectangle","id":"Rec01","name":"Box","width":50,"height":50}]}
    """##

    private static func source() throws -> PenDocument {
        let nodes = [
            component,
            ##"{"type":"ref","id":"Ref01","ref":"Cmp01","strokeDash":[9]}"##,
            ##"{"type":"rectangle","id":"Plain","width":4,"height":4,"strokeDash":[1,2]}"##,
        ].joined(separator: ",")
        return try PenParser.parse(Data(
            #"{"version":"2.26","children":[{"type":"page","id":"page","name":"Page 1","children":[\#(nodes)]}]}"#.utf8
        ))
    }

    private static let rootDash: [String: AnyCodable] = ["strokeDash": .array([.int(3)])]

    private static func peers() throws -> (EditableDocument, EditableDocument) {
        let source = try source()
        return (
            EditableDocument(from: source, peerID: PeerID(rawValue: "peerA")),
            EditableDocument(from: source, peerID: PeerID(rawValue: "peerB"))
        )
    }

    private static func refData(_ document: EditableDocument) throws -> PenNode.RefData {
        guard case let .ref(data)? = document.nodes["Ref01"]?.kind else {
            throw EditingError.notARefNode(id: "Ref01")
        }
        return data
    }

    @Test(
        "Undoing a retype into a ref with a root dash gives the node its own dash back",
        .disabled("7PbY9H: the inverse of an updateKind restores the kind only, and the moved dash stays")
    )
    func retypeUndo() throws {
        let session = try DocumentSession(document: Self.source(), author: Author(name: "a", peerID: PeerID(rawValue: "a")))
        let before = try #require(session.document.node(id: "Plain"))
        try session.submit(.local(LocalEdit(operations: [.updateKind(.init(
            nodeID: "Plain", kind: .ref(.init(ref: "Cmp01", rootOverrides: Self.rootDash))
        ))])))
        try session.submit(.undo)
        #expect(session.document.node(id: "Plain") == before)
    }

    @Test(
        "The prepared inverse of a raw root-override write naming the dash restores the ref",
        .disabled("7PbY9H: prepareInverse restores kind.rootOverrides only, and the moved dash stays")
    )
    func preparedInverse() throws {
        let document = try EditableDocument(from: Self.source())
        let before = try #require(document.node(id: "Ref01"))
        let operation = EditOperation.setProperties(.init(
            nodeID: "Ref01", properties: ["kind.rootOverrides": .dictionary(Self.rootDash)]
        ))
        let inverse = try document.prepareInverse(of: operation)
        try document.apply(operation)
        for step in inverse {
            try document.apply(step)
        }
        #expect(document.node(id: "Ref01") == before)
    }

    @Test(
        "A raw updateKind naming a dash among a ref's overrides reaches a peer in the stored form",
        .disabled("jXttad: the replica diffs the operation's kind, not the form the document stores"),
        arguments: [true, false]
    )
    func updateKindReplicates(onRoot: Bool) throws {
        let (a, b) = try Self.peers()
        var data = try Self.refData(a)
        if onRoot {
            data.rootOverrides = Self.rootDash
        } else {
            data.descendants = ["Rec01": PenDescendantOverride(properties: Self.rootDash)]
        }
        try b.applyRemote(a.applyLocal(.updateKind(.init(nodeID: "Ref01", kind: .ref(data)))))
        #expect(a.node(id: "Ref01") == b.node(id: "Ref01"))
    }

    @Test(
        "A raw updateCommon writing a null dash reaches a peer in the stored form",
        .disabled("jXttad: a peer drops the entry, so a ref that cleared its dash shows the component's"),
        arguments: ["Ref01", "Plain"]
    )
    func updateCommonNullReplicates(id: String) throws {
        let (a, b) = try Self.peers()
        var common = try #require(a.nodes[id]).common
        common.metadata?[woodcase: .strokeDash] = .null
        try b.applyRemote(a.applyLocal(.updateCommon(.init(nodeID: id, common: common))))
        #expect(a.node(id: id) == b.node(id: id))
    }
}
