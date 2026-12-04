//
//  CRDTCrossMoveCrashProbeTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Review probe: two peers move two containers into each other while a component graph
/// is memoized.
@MainActor
struct CRDTCrossMoveCrashProbeTests {
    private static func replica(_ name: String) throws -> EditableDocument {
        let source = #"""
        {"version":"2.26","children":[
         {"type":"frame","id":"outer","width":10,"height":10,"children":[
          {"type":"frame","id":"innr1","width":10,"height":10,"children":[]}]},
         {"type":"frame","id":"comp1","reusable":true,"width":10,"height":10,"children":[]}]}
        """#
        return try EditableDocument(from: PenParser.parse(Data(source.utf8)), peerID: PeerID(rawValue: name))
    }

    @Test(
        "Crossing moves of two containers apply on both peers",
        .disabled("Review of e5d3df0: stack overflow, a children cycle mid-batch; crashes the test process"),
        arguments: [["aaa", "bbb"], ["bbb", "aaa"]]
    )
    func crossingMoves(names: [String]) throws {
        let a = try Self.replica(names[0])
        let b = try Self.replica(names[1])
        let fromA = try a.applyLocal(.moveNode(.init(nodeID: "innr1", newParentID: "comp1", pageID: nil)))
        let fromB = try b.applyLocal(.moveNode(.init(nodeID: "comp1", newParentID: "innr1", pageID: nil)))
        #expect(a.componentLoops.isEmpty)
        #expect(b.componentLoops.isEmpty)

        a.applyRemote(fromB)
        b.applyRemote(fromA)

        #expect(a.materialize() == b.materialize())
    }
}
