//
//  MergeUndoReviewProbeTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Red probes for what a review of merging and undo found and left open. Each is
/// disabled until its fix lands.
@MainActor
struct MergeUndoReviewProbeTests {
    private typealias Fixture = PageMergeFixture

    private static let ana = Author(name: "ana", peerID: PeerID(rawValue: "ana"))

    @Test("a left-out move keeps the sibling order",
          .disabled("UxE78x: a left-out move is put back at the end of its old list"))
    func leftOutMoveOrder() throws {
        let base = try Fixture.document(Fixture.page("pa", [
            Fixture.component("compA"),
            Fixture.component("compB", [Fixture.rect("a"), Fixture.ref("mover", "compA"), Fixture.rect("z")]),
            Fixture.component("compC"),
        ]))
        // ours: compA instantiates compC; theirs: moves an instance of compA into compC.
        let ours = EditableDocument(from: base.materialize())
        try ours.apply(.insertNode(.init(node: PenNode(id: "back", common: PenNodeCommon(), kind: .ref(.init(ref: "compC"))), parentID: "compA", pageID: nil)))
        let theirs = EditableDocument(from: base.materialize())
        try theirs.apply(.moveNode(.init(nodeID: "mover", newParentID: "compC", pageID: nil)))
        let (merged, _) = Fixture.merge(base, ours, theirs)
        #expect(merged.children["compB"] == ["a", "mover", "z"])
    }

    private static func insertCase(movedOrder: [String]) throws -> (EditableDocument, MergeResult) {
        let base = try Fixture.document(Fixture.page("pa", [
            Fixture.component("compA"),
            Fixture.component("compB", [
                Fixture.rect("a"), Fixture.frame("box", [Fixture.rect("text"), Fixture.rect("text2")]), Fixture.rect("z"),
            ]),
        ]))
        let ours = EditableDocument(from: base.materialize())
        try ours.apply(.insertNode(.init(node: PenNode(id: "back", common: PenNodeCommon(), kind: .ref(.init(ref: "compB"))), parentID: "compA", pageID: nil)))
        let theirs = EditableDocument(from: base.materialize())
        try theirs.apply(.insertNode(.init(node: PenNode(id: "wrap", common: PenNodeCommon(reusable: true), kind: .frame(.init(children: [
            PenNode(id: "uses", common: PenNodeCommon(), kind: .ref(.init(ref: "compA"))),
        ]))), parentID: nil, pageID: nil)))
        try theirs.apply(.insertNode(.init(node: PenNode(id: "link", common: PenNodeCommon(), kind: .ref(.init(ref: "wrap"))), parentID: "compB", pageID: nil)))
        for id in movedOrder {
            try theirs.apply(.moveNode(.init(nodeID: id, newParentID: "wrap", pageID: nil)))
        }
        return Fixture.merge(base, ours, theirs)
    }

    @Test("a left-out insert gives a moved node back in its place",
          .disabled("UxE78x: a node given back from a left-out insert lands at the end of its old list"))
    func leftOutInsertOrder() throws {
        let (merged, _) = try Self.insertCase(movedOrder: ["box"])
        #expect(merged.children["compB"] == ["a", "box", "z"])
    }

    @Test("a failed edit whose first operation is refused leaves layout invalidation alone",
          .disabled("P3uIrD: a failed edit that wrote nothing invalidates the whole layout"))
    func failedEditLayout() throws {
        let session = try DocumentSession(document: Fixture.document(Fixture.page("pa", [Fixture.rect("rect")])).materialize(), author: Self.ana)
        let cache = LayoutCache()
        session.document._layoutCache = cache
        cache.clearDirtyNodes()
        let missing = EditOperation.deleteNode(.init(nodeID: "missing"))
        #expect(throws: (any Error).self) { try session.submit(.local(LocalEdit(operations: [missing, missing]))) }
        #expect(!cache.isFullyInvalidated)
    }

    @Test("a plain merge of a retype that changes extras",
          .disabled("ki01na: a merge of a retype into a ref with an unknown key trips the OpSequencer assertion"))
    func plainRetypeExtras() throws {
        let base = try Fixture.document(Fixture.page("pa", [Fixture.component("compA"), Fixture.frame("box", [], #""mystery":1"#)]))
        let theirs = try Fixture.document(Fixture.page("pa", [Fixture.component("compA"), #"{"type":"ref","id":"box","ref":"compA","mystery":2}"#]))
        let (merged, _) = Fixture.merge(base, EditableDocument(from: base.materialize()), theirs)
        #expect(merged.nodes["box"]?.extras == theirs.nodes["box"]?.extras)
    }

    @Test("a two-operation edit costs about the same however large the document",
          .disabled("AMgRun: a change of several operations copies the flat tables for its savepoint"))
    func multiOperationEditCost() throws {
        let small = try Self.twoOperationEdits(nodes: 400)
        let large = try Self.twoOperationEdits(nodes: 40000)
        #expect(large < small * 3)
    }

    /// The time 100 changes of two renames each take on a page of `nodes` rectangles.
    private static func twoOperationEdits(nodes: Int) throws -> Duration {
        let rects = (0 ..< nodes).map { Fixture.rect("n\($0)") }
        let session = try DocumentSession(document: Fixture.document(Fixture.page("pa", rects)).materialize(), author: ana)
        func rename(_ index: Int) -> EditOperation {
            .setProperties(.init(nodeID: "n\(index)", properties: ["common.name": "renamed"]))
        }
        return try ContinuousClock().measure {
            for index in 0 ..< 100 {
                try session.submit(.local(LocalEdit(operations: [rename(index), rename(index + 100)])))
            }
        }
    }
}
