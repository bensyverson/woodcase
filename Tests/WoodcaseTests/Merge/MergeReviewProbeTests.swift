//
//  MergeReviewProbeTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Red probes for merge defects a review found and left to be filed.
@MainActor
struct MergeReviewProbeTests {
    private typealias Fixture = PageMergeFixture

    /// A document whose `box` ours gives an instance of `comp` and theirs moves into
    /// `comp`: together a component loop, so theirs' move is left out.
    private static func loop(
        _ base: EditableDocument, theirs edit: (EditableDocument) throws -> Void
    ) throws -> (merged: EditableDocument, result: MergeResult) {
        let ours = EditableDocument(from: base.materialize())
        try ours.apply(.insertNode(EditOperation.InsertNode(
            node: PenNode(id: "inst", common: PenNodeCommon(), kind: .ref(PenNode.RefData(ref: "comp"))),
            parentID: "box", pageID: nil
        )))
        let theirs = EditableDocument(from: base.materialize())
        try theirs.apply(.moveNode(EditOperation.MoveNode(nodeID: "box", newParentID: "comp", pageID: nil)))
        try edit(theirs)
        return Fixture.merge(base, ours, theirs)
    }

    @Test(
        "A left-out move keeps its board on its page when the file gave the page's id to a node",
        .disabled("Issue E5GPde")
    )
    func leftOutMoveWithReusedPageID() throws {
        let base = try Fixture.document(
            Fixture.page("pa", [Fixture.component("comp")]),
            Fixture.page("pb", [Fixture.frame("box")]),
            Fixture.page("pc", [Fixture.frame("last")])
        )
        let (merged, _) = try Self.loop(base) { theirs in
            try theirs.apply(.deletePage(EditOperation.DeletePage(pageID: "pb")))
            try theirs.apply(.insertNode(EditOperation.InsertNode(
                node: PenNode(id: "pb", common: PenNodeCommon(), kind: .frame(PenNode.FrameData())),
                parentID: "last", pageID: nil
            )))
        }
        #expect(merged.pageID(containing: "box") != "pa")
    }

    @Test(
        "A left-out move keeps its board's place among its siblings",
        .disabled("Issue LpJT2y")
    )
    func leftOutMoveKeepsOrder() throws {
        let base = try Fixture.document(
            Fixture.page("pa", [Fixture.component("comp"), Fixture.frame("box"), Fixture.rect("rect")])
        )
        let (merged, _) = try Self.loop(base) { _ in }
        #expect(Fixture.layout(merged) == ["pa: comp box rect"])
    }

    @Test(
        "A left-out rewrite keeps the file's other changes to the node",
        .disabled("Issue ukLIZV")
    )
    func leftOutRewriteKeepsOtherProperties() throws {
        let base = try Fixture.document(Fixture.page("pa", [
            Fixture.component("compA", [Fixture.ref("inner", "compC")]),
            Fixture.component("compB"),
            Fixture.component("compC"),
        ]))
        let ours = EditableDocument(from: base.materialize())
        try ours.apply(.insertNode(EditOperation.InsertNode(
            node: PenNode(id: "back", common: PenNodeCommon(), kind: .ref(PenNode.RefData(ref: "compA"))),
            parentID: "compB", pageID: nil
        )))
        var inner = try #require(base.nodes["inner"])
        inner.common.name = "renamed"
        inner.kind = .ref(PenNode.RefData(ref: "compB"))
        let written = EditableDocument(from: base.materialize())
        written.nodes["inner"] = inner
        written.updateComponentRegistry(for: "inner")
        let theirs = EditableDocument(from: written.materialize())

        let (merged, result) = Fixture.merge(base, ours, theirs)

        #expect(result.conflicts.map(\.kind) == [.wouldCloseComponentLoop])
        #expect(merged.nodes["inner"]?.common.name == "renamed")
    }

    @Test(
        "A file that retypes a variants set and writes its former ref's overrides can be followed",
        .disabled("Issue 7WehwO")
    )
    func formerVariantsSetFollows() throws {
        let base = try EditableDocument(from: PageProofFixture.document())
        var generator = RandomEditGenerator(seed: 987)
        let ours = EditableDocument(from: base.materialize())
        for index in 0 ..< 30 {
            if let operation = generator.pageOperation(for: ours, label: "O", index: index) {
                _ = try? ours.apply(operation)
            }
        }
        let theirs = EditableDocument(from: base.materialize())
        for index in 0 ..< 30 {
            if let operation = generator.pageOperation(for: theirs, label: "T", index: index) {
                _ = try? theirs.apply(operation)
            }
        }
        _ = Fixture.merge(base, ours, theirs)
    }

    @Test(
        "Abandoning a half-applied merge that inserted an instance before its component restores the document",
        .disabled("Issue 2isZDS")
    )
    func abandonedMergeTakesBackAForwardInstance() throws {
        let base = try Fixture.document(Fixture.page("pa", [Fixture.rect("rect")]))
        let theirs = try Fixture.document(
            Fixture.page("pa", [Fixture.rect("rect"), Fixture.ref("inst", "comp"), Fixture.component("comp")])
        )
        let live = EditableDocument(from: base.materialize())
        let session = DocumentSession(editing: live, author: Author(name: "ana", peerID: PeerID(rawValue: "ana")), file: nil)
        var pending = PendingChange(logsActivity: false)
        for operation in DocumentMerge.diff(from: base, to: theirs) {
            try session.apply(operation, into: &pending)
        }
        session.abandon(pending, restoring: nil)
        #expect(Fixture.layout(live) == ["pa: rect"])
    }
}
