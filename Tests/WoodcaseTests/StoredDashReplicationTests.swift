//
//  StoredDashReplicationTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A raw operation replicates the node the writing replica stores, so a peer lands on
/// the same dash, a `null` one included.
@MainActor
struct StoredDashReplicationTests {
    private static let json = ##"""
    {"version":"2.26","children":[
     {"type":"frame","id":"Cmp01","name":"Card","reusable":true,"width":100,"height":100,"stroke":"#000000","strokeWidth":2,"strokeDash":[8,4],
      "children":[{"type":"rectangle","id":"Rec01","name":"Box","width":50,"height":50}]},
     {"type":"ref","id":"Ref01","ref":"Cmp01","strokeDash":[9]}]}
    """##

    @Test(
        "A raw updateKind clearing a dash among a ref's overrides reaches a peer in the stored form",
        arguments: [true, false]
    )
    func nullDashReplicates(onRoot: Bool) throws {
        let source = try PenParser.parse(Data(Self.json.utf8))
        let a = EditableDocument(from: source, peerID: PeerID(rawValue: "peerA"))
        let b = EditableDocument(from: source, peerID: PeerID(rawValue: "peerB"))
        guard case var .ref(data)? = a.nodes["Ref01"]?.kind else {
            Issue.record("Ref01 is not a ref")
            return
        }
        if onRoot {
            data.rootOverrides = ["strokeDash": .null]
        } else {
            data.descendants = ["Rec01": PenDescendantOverride(properties: ["strokeDash": .null])]
        }

        try b.applyRemote(a.applyLocal(.updateKind(.init(nodeID: "Ref01", kind: .ref(data)))))

        #expect(a.node(id: "Ref01") == b.node(id: "Ref01"))
    }
}
