//
//  RepointFillOrderTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A detaching delete whose slot-fill detaches depend on one another through a key it
/// moves on a third `ref`: no order of separate writes leaves each target in place.
@MainActor
struct RepointFillOrderTests {
    /// `Hhh` holds a repoint written out under a fill `ref`'s key, and the outer instance
    /// replaces the replacement with an instance of the component the fill `ref` places.
    /// `outerName` sorts that instance before or after the component holding the fill.
    private static func document(outerName: String) -> String {
        """
        {"version": "2.26", "children": [
          {"id": "Bt2", "type": "frame", "reusable": true, "width": 40, "height": 20},
          {"id": "Box", "type": "frame", "reusable": true, "children": [
            {"id": "Hol", "type": "frame", "slot": [], "width": 200, "height": 80}]},
          {"id": "Pee", "type": "frame", "name": "Pee", "reusable": true, "children": [
            {"id": "Hst", "type": "ref", "ref": "Box", "descendants": {"Hol": {"children": [
              {"id": "Fff", "type": "ref", "ref": "Bt2"}]}}}]},
          {"id": "Wee", "type": "frame", "reusable": true, "children": [
            {"id": "Hhh", "type": "ref", "ref": "Pee", "descendants": {"Fff":
              {"type": "frame", "id": "Cpy", "width": 60, "height": 30}}}]},
          {"id": "Uwee", "name": "\(outerName)", "type": "ref", "ref": "Wee", "descendants": {"Cpy":
            {"type": "ref", "id": "Rpl", "ref": "Bt2", "width": 44}}}
        ]}
        """
    }

    enum Route: CaseIterable {
        case library, inverse, collaborative, planner
    }

    @Test(
        "A delete detaches a replacement keyed over a replaced fill ref, whichever is written first",
        arguments: Route.allCases, ["Aaa", "Zed"]
    )
    func overReplacedFillRef(route: Route, outerName: String) throws {
        let document = try RepointDetachFixture.editable(
            Self.document(outerName: outerName), collaborative: route == .collaborative
        )
        let drawn = try RepointDetachFixture.drawings(document)
        let before = try RepointDetachFixture.encoded(document)
        let delete = EditOperation.deleteNode(.init(nodeID: "Bt2", instances: .detach))

        switch route {
        case .library:
            try document.apply(delete)
        case .collaborative:
            _ = try document.applyLocal(delete)
        case .planner:
            let plan = try EditPlanner.planDelete(
                nodeIDs: ["Bt2"], components: .detach, in: document, layout: PageVerbFixture.layout(document)
            )
            for operation in plan.operations {
                try document.apply(operation)
            }
        case .inverse:
            let inverse = try document.prepareInverse(of: delete)
            try document.apply(delete)
            for operation in inverse {
                try document.apply(operation)
            }
            #expect(try RepointDetachFixture.encoded(document) == before)
            return
        }

        try RepointDetachFixture.expectSameDrawings(document, as: drawn)
    }
}
