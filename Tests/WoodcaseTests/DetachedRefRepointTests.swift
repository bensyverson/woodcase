//
//  DetachedRefRepointTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// An outer instance that repoints a `ref` goes on drawing the component it chose when
/// that `ref` is detached under it: its repoint becomes a replacement of the copy.
@MainActor
struct DetachedRefRepointTests {
    private typealias Fixture = RepointDetachFixture

    @Test("A plain detach keeps what a repointing instance draws", arguments: [false, true])
    func plainDetach(collaborative: Bool) throws {
        let document = try Fixture.editable(Fixture.repointsOfDetached, collaborative: collaborative)
        let drawn = try Fixture.drawings(document)

        _ = try document.applyLocal(.detachRef(.init(refNodeID: "Nst")))

        try Fixture.expectSameDrawings(document, as: drawn)
    }

    @Test(
        "A detaching delete keeps what a repointing instance draws",
        arguments: ["Btn", "Bt2", "Grp"], [false, true]
    )
    func detachingDelete(component: String, collaborative: Bool) throws {
        let document = try Fixture.editable(Fixture.repointsOfDetached, collaborative: collaborative)
        let drawn = try Fixture.drawings(document)

        _ = try document.applyLocal(.deleteNode(.init(nodeID: component, instances: .detach)))

        try Fixture.expectSameDrawings(document, as: drawn)
    }

    @Test("A planned delete of both the repointed ref's component and the one it names keeps the drawings")
    func bothComponentsDeleted() throws {
        let document = try Fixture.editable(Fixture.repointsOfDetached)
        let drawn = try Fixture.drawings(document)
        let plan = try EditPlanner.planDelete(
            nodeIDs: ["Btn", "Alt"], components: .detach, in: document, layout: PageVerbFixture.layout(document)
        )

        for operation in plan.operations {
            try document.apply(operation)
        }

        try Fixture.expectSameDrawings(document, as: drawn)
    }
}
