//
//  PageMergeLoopTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// The component-loop rule where the external side also dropped a page.
@MainActor
struct PageMergeLoopTests {
    private typealias Fixture = PageMergeFixture

    @Test("A page the file dropped with a left-out move comes back with its header, in its place")
    func leftOutMoveRestoresItsPageWhole() throws {
        let base = try Fixture.document(
            Fixture.page("pa", [Fixture.component("comp")]),
            Fixture.page("pb", [Fixture.frame("box")], name: "Bee", extras: #""zz":1"#),
            Fixture.page("pc", [Fixture.rect("rect")])
        )
        let ours = EditableDocument(from: base.materialize())
        try ours.apply(.insertNode(EditOperation.InsertNode(
            node: PenNode(id: "inst", common: PenNodeCommon(), kind: .ref(PenNode.RefData(ref: "comp"))),
            parentID: "box", pageID: nil
        )))
        let theirs = EditableDocument(from: base.materialize())
        try theirs.apply(.moveNode(EditOperation.MoveNode(nodeID: "box", newParentID: "comp", pageID: nil)))
        try theirs.apply(.deletePage(EditOperation.DeletePage(pageID: "pb")))

        let (merged, result) = Fixture.merge(base, ours, theirs)

        #expect(result.conflicts.map(\.kind) == [.wouldCloseComponentLoop])
        #expect(Fixture.layout(merged) == ["pa: comp", "pb: box", "pc: rect"])
        #expect(merged.page(id: "pb")?.header == base.page(id: "pb")?.header)
    }
}
