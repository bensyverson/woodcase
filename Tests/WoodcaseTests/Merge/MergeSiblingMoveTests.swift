//
//  MergeSiblingMoveTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A merge moves only the siblings whose order changed. A move it makes is a write of
/// that node's place: `undo` past a merge row and a session's own undo both treat the
/// node as the other writer's, so a node that only slid up or down a list must not be
/// moved at all.
@MainActor
struct MergeSiblingMoveTests {
    private typealias F = MergeFixture

    private static let ids = ["a", "b", "c", "d", "e"]

    private static func boxed(_ order: [String]) -> String {
        F.frame("box", order.map { F.rect($0) }.joined(separator: ","))
    }

    private static func moved(_ operations: [EditOperation]) -> [String] {
        operations.compactMap { operation in
            guard case let .moveNode(move) = operation else { return nil }
            return move.nodeID
        }
    }

    private static func permutations(_ ids: [String]) -> [[String]] {
        guard !ids.isEmpty else { return [[]] }
        return ids.indices.flatMap { index in
            var rest = ids
            let first = rest.remove(at: index)
            return permutations(rest).map { [first] + $0 }
        }
    }

    /// The length of the longest run of `order`, not necessarily adjacent, that is
    /// already in ``ids`` order.
    private static func longestKept(_ order: [String]) -> Int {
        var best: [Int] = []
        for (index, id) in order.enumerated() {
            let before = (0 ..< index).filter { order[$0] < id }.map { best[$0] }.max() ?? 0
            best.append(before + 1)
        }
        return best.max() ?? 0
    }

    @Test("Reordering a list moves as few of its members as reach the new order")
    func fewestMoves() throws {
        for order in Self.permutations(Self.ids) {
            let source = try F.document(Self.boxed(Self.ids))
            let target = try F.document(Self.boxed(order))
            let operations = DocumentMerge.diff(from: source, to: target)
            for operation in operations {
                try source.apply(operation)
            }
            #expect(source.materialize() == target.materialize(), "\(order)")
            #expect(Self.moved(operations).count == Self.ids.count - Self.longestKept(order), "\(order)")
        }
    }

    /// What the other side does to the first member of the list.
    enum Change: CaseIterable {
        case removed
        /// Into a container whose list the merge makes after this one.
        case movedOut
    }

    @Test("Removing or moving away one member moves none of its siblings", arguments: Change.allCases)
    func siblingsStayPut(change: Change) throws {
        let to = switch change {
        case .removed: Self.boxed(["b", "c", "d", "e"])
        case .movedOut: Self.boxed(["b", "c", "d", "e"]) + "," + F.frame("zzz", F.rect("a"))
        }
        let from = Self.boxed(Self.ids) + (change == .movedOut ? "," + F.frame("zzz") : "")
        let source = try F.document(from)
        let target = try F.document(to)
        let operations = DocumentMerge.diff(from: source, to: target)
        for operation in operations {
            try source.apply(operation)
        }
        #expect(source.materialize() == target.materialize())
        #expect(Self.moved(operations).allSatisfy { $0 == "a" })
    }

    @Test("A session undoes its own move after another writer deletes a sibling above")
    func sessionUndoesItsMove() throws {
        let original = try F.document(Self.boxed(Self.ids)).materialize()
        let session = DocumentSession(
            document: original, author: Author(name: "ana", peerID: PeerID(rawValue: "ana")), merger: .threeWay
        )
        let theirs = EditableDocument(from: original)
        try theirs.apply(.deleteNode(.init(nodeID: "a")))
        try session.submit(.local(LocalEdit(operations: [
            .moveNode(.init(nodeID: "e", newParentID: "box", index: 1, pageID: nil)),
        ])))
        try session.submit(.file(theirs.materialize(), author: Author(name: "claude", peerID: PeerID(rawValue: "claude"))))

        let change = try session.submit(.undo)

        #expect(change.kept.isEmpty)
        #expect(session.document.children["box"] == ["b", "c", "d", "e"])
    }
}
