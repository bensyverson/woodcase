//
//  CRDTCrossMoveTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Peers moving containers into one another: the flat store stays a forest through every
/// step of a delivery, and no operation sequence can close a loop in it.
@MainActor
struct CRDTCrossMoveTests {
    private static let source = #"""
    {"version":"2.26","children":[
     {"type":"frame","id":"outer","width":10,"height":10,"children":[
      {"type":"frame","id":"innr1","width":10,"height":10,"children":[]}]},
     {"type":"frame","id":"comp1","reusable":true,"width":10,"height":10,"children":[]},
     {"type":"frame","id":"boxC1","width":10,"height":10,"children":[]}]}
    """#

    private static func replica(_ name: String) throws -> EditableDocument {
        try EditableDocument(from: PenParser.parse(Data(source.utf8)), peerID: PeerID(rawValue: name))
    }

    private static func move(_ nodeID: String, into parentID: String?) -> EditOperation {
        .moveNode(.init(nodeID: nodeID, newParentID: parentID, pageID: nil))
    }

    /// Where a flat store is not a forest: a child entry its parent link does not name,
    /// a node listed twice, or a parent chain that returns to itself.
    private static func faults(_ document: EditableDocument) -> [String] {
        var faults: [String] = []
        var seen: Set<String> = []
        for (parentID, list) in document.children {
            for childID in list {
                if document.parents[childID] != parentID {
                    faults.append("\(parentID) lists \(childID), whose parent is \(document.parents[childID] ?? "root")")
                }
                if !seen.insert(childID).inserted {
                    faults.append("\(childID) listed twice")
                }
            }
        }
        for rootID in document.firstPageRootIDs {
            if document.parents[rootID] != nil {
                faults.append("root \(rootID) has parent \(document.parents[rootID] ?? "")")
            }
            if !seen.insert(rootID).inserted {
                faults.append("\(rootID) listed twice")
            }
        }
        for nodeID in document.parents.keys {
            var chain: Set<String> = [nodeID]
            var current = nodeID
            while let parent = document.parents[current] {
                guard chain.insert(parent).inserted else {
                    faults.append("parent loop through \(nodeID)")
                    break
                }
                current = parent
            }
        }
        return faults.sorted()
    }

    /// Delivers operations one at a time without reconciliation, checking after each.
    private static func step(_ operations: [CRDTOperation], into document: EditableDocument) {
        for operation in operations {
            document.applyRemoteMutations(operation)
            #expect(faults(document) == [], "after \(operation.payload)")
        }
    }

    private static func operation(_ time: UInt64, _ payload: CRDTOperation.Payload) -> CRDTOperation {
        CRDTOperation(id: Timestamp(time: time, peerID: PeerID(rawValue: "zzz")), dependencies: VectorClock(), payload: payload)
    }

    @Test("Crossing moves of two containers apply on both peers", arguments: [["aaa", "bbb"], ["bbb", "aaa"]])
    func crossingMoves(names: [String]) throws {
        let a = try Self.replica(names[0])
        let b = try Self.replica(names[1])
        let fromA = try a.applyLocal(Self.move("innr1", into: "comp1"))
        let fromB = try b.applyLocal(Self.move("comp1", into: "innr1"))
        #expect(a.componentLoops.isEmpty)
        #expect(b.componentLoops.isEmpty)

        a.applyRemote(fromB)
        b.applyRemote(fromA)

        #expect(a.materialize() == b.materialize())
        #expect(Self.faults(a) == [])
        #expect(a.componentLoops.isEmpty)
    }

    @Test("The flat store stays a forest after every operation of a crossing move", arguments: [["aaa", "bbb"], ["bbb", "aaa"]])
    func forestAtEveryStep(names: [String]) throws {
        let a = try Self.replica(names[0])
        let b = try Self.replica(names[1])
        let fromA = try a.applyLocal(Self.move("innr1", into: "comp1"))
        let fromB = try b.applyLocal(Self.move("comp1", into: "innr1"))

        Self.step(fromB, into: a)
        Self.step(fromA, into: b)
    }

    @Test(
        "Three containers moved around a ring converge on a fourth replica in any order",
        arguments: [[0, 1, 2], [0, 2, 1], [1, 0, 2], [1, 2, 0], [2, 0, 1], [2, 1, 0]]
    )
    func ringOfMoves(order: [Int]) throws {
        let peers = try ["aaa", "bbb", "ccc"].map(Self.replica)
        let moves = try [
            peers[0].applyLocal(Self.move("innr1", into: "comp1")),
            peers[1].applyLocal(Self.move("comp1", into: "boxC1")),
            peers[2].applyLocal(Self.move("boxC1", into: "innr1")),
        ]
        let watcher = try Self.replica("ddd")
        #expect(watcher.componentLoops.isEmpty)
        let stepper = try Self.replica("eee")

        for index in order {
            watcher.applyRemote(moves[index])
            #expect(watcher.componentLoops.isEmpty)
            Self.step(moves[index], into: stepper)
        }
        for (index, peer) in peers.enumerated() {
            peer.applyRemote(order.filter { $0 != index }.flatMap { moves[$0] })
            #expect(peer.materialize() == watcher.materialize())
            #expect(Self.faults(peer) == [])
        }
    }

    @Test("A peer that lists a node under its own descendant closes no loop")
    func hostileListInsert() throws {
        let document = try Self.replica("aaa")
        #expect(document.componentLoops.isEmpty)

        Self.step([
            Self.operation(100, .listInsert(.init(
                listID: "innr1", elementID: "outer", afterPositionID: nil,
                positionTimestamp: Timestamp(time: 101, peerID: PeerID(rawValue: "zzz"))
            ))),
            Self.operation(102, .listInsert(.init(
                listID: "comp1", elementID: "comp1", afterPositionID: nil,
                positionTimestamp: Timestamp(time: 103, peerID: PeerID(rawValue: "zzz"))
            ))),
        ], into: document)

        #expect(document.componentLoops.isEmpty)
    }

    @Test("A parent link that would close a loop leaves the node at the root")
    func loopingParentLinkRefused() throws {
        let document = try Self.replica("aaa")
        #expect(document.componentLoops.isEmpty)

        document.applyMutation(.setParent(nodeID: "outer", parentID: "innr1"))
        document.applyMutation(.setParent(nodeID: "comp1", parentID: "comp1"))

        #expect(Self.faults(document) == [])
        #expect(document.parents["outer"] == nil)
        #expect(document.parents["comp1"] == nil)
    }

    @Test("The descendant walk ends on a children map that loops")
    func descendantWalkEnds() throws {
        let document = try Self.replica("aaa")
        document.children["innr1"] = ["outer"]

        #expect(document.descendantIDs(of: "outer") == ["outer", "innr1"])
    }
}
