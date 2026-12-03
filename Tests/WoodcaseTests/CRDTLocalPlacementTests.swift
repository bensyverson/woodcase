//
//  CRDTLocalPlacementTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A local insert, move or retype lands where the author asked, and a peer that receives
/// only the author's operations lands on the same bytes — from a freshly seeded replica,
/// from a joiner, and after concurrent edits have left stale list entries behind.
@MainActor
struct CRDTLocalPlacementTests {
    private static let source: String = {
        func rectangles(_ prefix: String) -> String {
            (0 ... 4).map { #"{"type":"rectangle","id":"\#(prefix)\#($0)","width":1,"height":1}"# }.joined(separator: ",")
        }
        return #"""
        {"version":"2.26","children":[
         {"type":"frame","id":"boxA1","width":10,"height":10,"children":[\#(rectangles("a"))]},
         {"type":"frame","id":"boxB1","width":10,"height":10,"children":[\#(rectangles("b"))]},
         \#(rectangles("r"))]}
        """#
    }()

    private static func document() throws -> PenDocument {
        try PenParser.parse(Data(source.utf8))
    }

    private static func replica(_ name: String) throws -> EditableDocument {
        try EditableDocument(from: document(), peerID: PeerID(rawValue: name))
    }

    private static func rectangle(_ id: String) -> PenNode {
        PenNode(id: id, common: PenNodeCommon(), kind: .rectangle(PenNode.RectangleData()))
    }

    private static func bytes(_ document: EditableDocument) throws -> String {
        try #require(String(data: PenParser.encodeForFile(document.materialize()), encoding: .utf8))
    }

    private static func ids(_ parentID: String?, in document: EditableDocument) -> [String] {
        parentID.map { document.children[$0] ?? [] } ?? document.rootIDs(onPage: document.firstPageID)
    }

    /// Applies `operation` on one fresh replica, sends it to another, and holds both to
    /// what the operation does outside a collaboration.
    private static func check(_ operation: EditOperation, sourceLocation: SourceLocation = #_sourceLocation) throws {
        let plain = try EditableDocument(from: document())
        let author = try replica("peerA")
        let peer = try replica("peerB")

        try plain.apply(operation)
        try peer.applyRemote(author.applyLocal(operation))

        let expected = try bytes(plain)
        #expect(try bytes(author) == expected, "author, \(operation)", sourceLocation: sourceLocation)
        #expect(try bytes(peer) == expected, "peer, \(operation)", sourceLocation: sourceLocation)
    }

    @Test("An insert at any index reaches a peer in place", arguments: [nil, "boxA1"] as [String?])
    func insert(parentID: String?) throws {
        let count = try Self.ids(parentID, in: Self.replica("count")).count
        for index in [nil] + (0 ... count).map(Optional.some) {
            try Self.check(.insertNode(.init(node: Self.rectangle("new"), parentID: parentID, index: index, pageID: nil)))
        }
    }

    @Test("A move within a list, to any index, reaches a peer in place", arguments: [nil, "boxA1"] as [String?])
    func moveWithin(parentID: String?) throws {
        let siblings = try Self.ids(parentID, in: Self.replica("count"))
        for nodeID in siblings {
            for index in [nil] + (0 ..< siblings.count).map(Optional.some) {
                try Self.check(.moveNode(.init(nodeID: nodeID, newParentID: parentID, index: index, pageID: nil)))
            }
        }
    }

    @Test(
        "A move across lists, to any index, reaches a peer in place",
        arguments: [["boxA1", "boxB1"], ["boxA1", ""], ["", "boxB1"]]
    )
    func moveAcross(lists: [String]) throws {
        let from = lists[0].isEmpty ? nil : lists[0]
        let to = lists[1].isEmpty ? nil : lists[1]
        let initial = try Self.replica("count")
        let count = Self.ids(to, in: initial).count
        for nodeID in Self.ids(from, in: initial) where nodeID != "boxB1" {
            for index in [nil] + (0 ... count).map(Optional.some) {
                try Self.check(.moveNode(.init(nodeID: nodeID, newParentID: to, index: index, pageID: nil)))
            }
        }
    }

    @Test("A retype keeps its place on a peer", arguments: [nil, "boxA1"] as [String?])
    func retype(parentID: String?) throws {
        for nodeID in try Self.ids(parentID, in: Self.replica("count")) where !nodeID.hasPrefix("box") {
            try Self.check(.updateKind(.init(nodeID: nodeID, kind: .ellipse(PenNode.EllipseData()))))
        }
    }

    @Test(
        "Concurrent inserts from two fresh replicas converge, each beside the sibling it followed",
        arguments: [[2, 4], [3, 3], [1, 4]]
    )
    func concurrentInserts(indices: [Int]) throws {
        let a = try Self.replica("peerA")
        let b = try Self.replica("peerB")
        let before = Self.ids("boxA1", in: a)

        let fromA = try a.applyLocal(.insertNode(.init(node: Self.rectangle("fromA"), parentID: "boxA1", index: indices[0], pageID: nil)))
        let fromB = try b.applyLocal(.insertNode(.init(node: Self.rectangle("fromB"), parentID: "boxA1", index: indices[1], pageID: nil)))
        a.applyRemote(fromB)
        b.applyRemote(fromA)

        #expect(try Self.bytes(a) == Self.bytes(b))
        let after = Self.ids("boxA1", in: a)
        #expect(after.filter { before.contains($0) } == before)
        for (id, index) in zip(["fromA", "fromB"], indices) {
            let position = try #require(after.firstIndex(of: id))
            let preceding = after[..<position].filter { before.contains($0) }
            #expect(preceding.count == index, "\(id) in \(after)")
        }
    }

    @Test("Concurrent moves and retypes from two fresh replicas converge")
    func concurrentMovesAndRetypes() throws {
        let a = try Self.replica("peerA")
        let b = try Self.replica("peerB")

        let fromA = try a.applyLocal(.moveNode(.init(nodeID: "a1", newParentID: "boxB1", index: 2, pageID: nil)))
            + a.applyLocal(.updateKind(.init(nodeID: "r2", kind: .ellipse(PenNode.EllipseData()))))
        let fromB = try b.applyLocal(.moveNode(.init(nodeID: "b3", newParentID: "boxA1", index: 4, pageID: nil)))
            + b.applyLocal(.insertNode(.init(node: Self.rectangle("fromB"), parentID: nil, index: 4, pageID: nil)))
        a.applyRemote(fromB)
        b.applyRemote(fromA)

        #expect(try Self.bytes(a) == Self.bytes(b))
        #expect(Self.ids("boxA1", in: a) == ["a0", "a2", "a3", "b3", "a4"])
        #expect(Self.ids("boxB1", in: a) == ["b0", "b1", "a1", "b2", "b4"])
        // A retype goes back after its predecessor, where fromB was also inserted:
        // either may read first.
        let roots = Self.ids(nil, in: a)
        #expect(roots.filter { $0 != "fromB" } == ["boxA1", "boxB1", "r0", "r1", "r2", "r3", "r4"])
        #expect(roots.dropFirst(3).prefix(4).contains("fromB"), "\(roots)")
    }

    @Test("A joiner from an unedited donor places its first edit where the donor receives it")
    func joinerEditsFirst() throws {
        let donor = try Self.replica("peerA")
        let transfer = try #require(donor.stateTransfer())
        let data = try JSONEncoder().encode(transfer)
        let joiner = try EditableDocument(
            joining: JSONDecoder().decode(CRDTStateTransfer.self, from: data), peerID: PeerID(rawValue: "peerB")
        )

        try donor.applyRemote(joiner.applyLocal(.insertNode(.init(node: Self.rectangle("new"), parentID: "boxA1", index: 4, pageID: nil))))

        #expect(Self.ids("boxA1", in: joiner) == ["a0", "a1", "a2", "a3", "new", "a4"])
        #expect(try Self.bytes(donor) == Self.bytes(joiner))
    }

    @Test(
        "After two peers moved one node to different parents, a further edit reaches a peer in place",
        arguments: ["insert", "reorder"]
    )
    func afterConcurrentMoves(edit: String) throws {
        // Each replica takes a turn as the later writer, so both the winning and the
        // losing list are edited.
        for list in ["boxA1", "boxB1"] {
            let a = try Self.replica("peerA")
            let b = try Self.replica("peerB")
            let fromA = try a.applyLocal(.moveNode(.init(nodeID: "r0", newParentID: "boxA1", index: 1, pageID: nil)))
            let fromB = try b.applyLocal(.moveNode(.init(nodeID: "r0", newParentID: "boxB1", index: 1, pageID: nil)))
            a.applyRemote(fromB)
            b.applyRemote(fromA)
            let merged = try Self.bytes(b)
            try #require(try Self.bytes(a) == merged)

            var expected = Self.ids(list, in: a)
            let operation: EditOperation
            switch edit {
            case "insert":
                expected.insert("new", at: 3)
                operation = .insertNode(.init(node: Self.rectangle("new"), parentID: list, index: 3, pageID: nil))
            default:
                let last = expected.removeLast()
                expected.insert(last, at: 3)
                operation = .moveNode(.init(nodeID: last, newParentID: list, index: 3, pageID: nil))
            }
            try b.applyRemote(a.applyLocal(operation))

            #expect(Self.ids(list, in: a) == expected, "\(list)")
            #expect(try Self.bytes(a) == Self.bytes(b), "\(list)")
        }
    }

    @Test("A node two peers moved within one list goes where its next move puts it")
    func movedAgainAfterConcurrentReorders() throws {
        let a = try Self.replica("peerA")
        let b = try Self.replica("peerB")
        let fromA = try a.applyLocal(.moveNode(.init(nodeID: "a0", newParentID: "boxA1", index: 1, pageID: nil)))
        let fromB = try b.applyLocal(.moveNode(.init(nodeID: "a0", newParentID: "boxA1", index: 2, pageID: nil)))
        a.applyRemote(fromB)
        b.applyRemote(fromA)
        let merged = try Self.bytes(b)
        try #require(try Self.bytes(a) == merged)
        var expected = Self.ids("boxA1", in: a).filter { $0 != "a0" }
        expected.append("a0")

        try b.applyRemote(a.applyLocal(.moveNode(.init(nodeID: "a0", newParentID: "boxA1", pageID: nil))))

        #expect(Self.ids("boxA1", in: a) == expected)
        #expect(try Self.bytes(a) == Self.bytes(b))
    }

    /// Two replicas on which `r0` and `r2` were moved into a frame one peer deleted: they
    /// settle at the root, in no root list entry, after every node that has one.
    private static func orphaned() throws -> (EditableDocument, EditableDocument) {
        let a = try replica("peerA")
        let b = try replica("peerB")
        let moves = try a.applyLocal(.moveNode(.init(nodeID: "r2", newParentID: "boxA1", pageID: nil)))
            + a.applyLocal(.moveNode(.init(nodeID: "r0", newParentID: "boxA1", pageID: nil)))
        let delete = try b.applyLocal(.deleteNode(.init(nodeID: "boxA1")))
        a.applyRemote(delete)
        b.applyRemote(moves)
        let merged = try bytes(b)
        try #require(try bytes(a) == merged)
        try #require(ids(nil, in: a) == ["boxB1", "r1", "r3", "r4", "r0", "r2"])
        return (a, b)
    }

    @Test(
        "An edit beside nodes no list entry places reaches a peer in place",
        arguments: ["append", "insert between", "move to end", "retype one"]
    )
    func besideOrphans(edit: String) throws {
        let (a, b) = try Self.orphaned()
        let node = Self.rectangle("new")
        let (operation, expected): (EditOperation, [String]) = switch edit {
        case "append":
            (.insertNode(.init(node: node, parentID: nil, index: nil, pageID: nil)),
             ["boxB1", "r1", "r3", "r4", "r0", "r2", "new"])
        case "insert between":
            (.insertNode(.init(node: node, parentID: nil, index: 5, pageID: nil)),
             ["boxB1", "r1", "r3", "r4", "r0", "new", "r2"])
        case "move to end":
            (.moveNode(.init(nodeID: "r1", pageID: nil)),
             ["boxB1", "r3", "r4", "r0", "r2", "r1"])
        default:
            (.updateKind(.init(nodeID: "r2", kind: .ellipse(PenNode.EllipseData()))),
             ["boxB1", "r1", "r3", "r4", "r0", "r2"])
        }

        try b.applyRemote(a.applyLocal(operation))

        #expect(Self.ids(nil, in: a) == expected)
        #expect(try Self.bytes(a) == Self.bytes(b))
    }

    @Test("Giving an unlisted node its entry is not a change to its place")
    func adoptionKeys() throws {
        let (a, b) = try Self.orphaned()

        let operations = try a.applyLocal(.insertNode(.init(node: Self.rectangle("new"), parentID: nil, pageID: nil)))
        let adoptions = operations.filter {
            guard case let .listInsert(insert) = $0.payload else { return false }
            return insert.elementID != "new"
        }

        #expect(adoptions.count == 2)
        #expect(adoptions.flatMap { ChangeKey.keys(ofRemote: $0, in: b) } == [])
    }

    @Test("A move of a node no list holds an entry for reaches a peer")
    func moveWithoutAnEntry() throws {
        let a = try Self.replica("peerA")
        let b = try Self.replica("peerB")
        let list = try #require(a.crdtDocument?.childrenLists["boxA1"])
        let entry = try #require(list.positionID(atIndex: 4))
        let removal = CRDTOperation(
            id: Timestamp(time: 50, peerID: PeerID(rawValue: "peerC")), dependencies: VectorClock(),
            payload: .listDelete(.init(listID: "boxA1", positionID: entry))
        )
        a.applyRemote(removal)
        b.applyRemote(removal)

        try b.applyRemote(a.applyLocal(.moveNode(.init(nodeID: "a4", newParentID: "boxB1", index: 1, pageID: nil))))

        #expect(Self.ids("boxB1", in: b) == ["b0", "a4", "b1", "b2", "b3", "b4"])
        #expect(try Self.bytes(a) == Self.bytes(b))
    }

    @Test(
        "A peer that only receives one author's random edits holds the author's bytes after every one",
        arguments: [UInt64(3), 5, 7, 8, 9, 12, 13, 14, 16, 19, 20, 2026]
    )
    func oneAuthor(seed: UInt64) throws {
        var generator = RandomEditGenerator(seed: seed)
        let base = FuzzFixture.document()
        let author = EditableDocument(from: base, peerID: PeerID(rawValue: "peerA"))
        let peer = EditableDocument(from: base, peerID: PeerID(rawValue: "peerB"))

        for step in 0 ..< 150 {
            guard let operation = generator.operation(for: author, label: "A", index: step),
                  let batch = try? author.applyLocal(operation)
            else { continue }
            peer.applyRemote(batch)
            let expected = try Self.bytes(author)
            let actual = try Self.bytes(peer)
            try #require(actual == expected, "step \(step): \(operation)")
        }
    }

    @Test(
        "Peers that edit at once and then by turns hold the same bytes after every turn",
        arguments: [UInt64(1), 4, 5]
    )
    func concurrentThenByTurns(seed: UInt64) throws {
        var generator = RandomEditGenerator(seed: seed)
        let base = FuzzFixture.document()
        let peers = ["A", "B"].map { EditableDocument(from: base, peerID: PeerID(rawValue: "peer\($0)")) }

        func edits(_ peer: Int, _ count: Int, from start: Int) -> [CRDTOperation] {
            (start ..< start + count).flatMap { step -> [CRDTOperation] in
                let label = peer == 0 ? "A" : "B"
                guard let operation = generator.operation(for: peers[peer], label: label, index: step) else { return [] }
                return (try? peers[peer].applyLocal(operation)) ?? []
            }
        }

        for round in 0 ..< 12 {
            let fromA = edits(0, 5, from: round * 20)
            let fromB = edits(1, 5, from: round * 20)
            peers[0].applyRemote(fromB)
            peers[1].applyRemote(fromA)
            let merged = try Self.bytes(peers[0])
            try #require(try Self.bytes(peers[1]) == merged, "round \(round), at once")

            for turn in 0 ..< 6 {
                let author = turn % 2
                peers[1 - author].applyRemote(edits(author, 1, from: round * 20 + 5 + turn))
                let expected = try Self.bytes(peers[author])
                try #require(try Self.bytes(peers[1 - author]) == expected, "round \(round), turn \(turn)")
            }
        }
    }
}
