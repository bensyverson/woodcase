//
//  RepointDetachOpenProbeTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Detaching deletes that still strand keys or double ids: red probes from the review of
/// 30e0d60, each failing before it too.
@MainActor
struct RepointDetachOpenProbeTests {
    private typealias Fixture = RepointDetachFixture
    private typealias Documents = RepointMoveSiblingFixture

    /// A stored instance's copy holds a key through a slot fill inside a component,
    /// which the same delete detaches in place.
    private static let fillKeyInACopy = """
    {"version": "2.26", "children": [
      {"id": "Box", "type": "frame", "reusable": true, "children": [
        {"id": "Hol", "type": "frame", "slot": [], "width": 200, "height": 80}]},
      {"id": "Www", "type": "frame", "reusable": true, "children": [
        {"id": "Hst", "type": "ref", "ref": "Box", "descendants": {"Hol": {"children": [
          {"id": "Fil", "type": "ref", "ref": "Gon"}]}}}]},
      {"id": "Grp", "type": "frame", "children": [
        {"id": "Gon", "type": "frame", "reusable": true, "width": 80, "height": 40, "children": [
          {"id": "Lbl", "type": "text", "content": "Default"}]},
        {"id": "Dee", "type": "frame", "reusable": true, "children": [
          {"id": "Rrr", "type": "ref", "ref": "Www", "descendants": {"Fil/Lbl": {"content": "MINE"}}}]}]},
      {"id": "Udee", "type": "ref", "ref": "Dee"},
      {"id": "Uwww", "type": "ref", "ref": "Www", "descendants": {"Fil/Lbl": {"content": "OUTER"}}}
    ]}
    """

    private func expectDeletesKeepDrawings(_ json: String, _ targets: [String]) throws {
        let document = try Fixture.editable(json)
        let drawn = try Fixture.drawings(document)

        for target in targets {
            try document.apply(.deleteNode(.init(nodeID: target, instances: .detach)))
        }

        try Fixture.expectSameDrawings(document, as: drawn)
    }

    @Test(
        "A key in a detach's copy follows a fill detached in the same delete",
        .disabled("sQ3m7U: review of 30e0d60")
    )
    func fillKeyInCopy() throws {
        try expectDeletesKeepDrawings(Self.fillKeyInACopy, ["Grp"])
    }

    @Test(
        "Detaching two instances of a component holding a slot fill writes no id twice",
        .disabled("dO6vz3: review of 30e0d60")
    )
    func fillContentIDs() throws {
        let document = try Fixture.editable(Documents.repointDeepInAFillCopy)

        try document.apply(.deleteNode(.init(nodeID: "Www", instances: .detach)))

        let doubled = try Fixture.duplicateIDs(document)
        #expect(doubled.isEmpty, "\(doubled)")
    }

    @Test(
        "A second detaching delete keeps every drawing a first one left",
        .disabled("DEm8OY: review of 30e0d60"),
        arguments: [
            ("two detaches, Crd first", ["Alt", "Gon"]),
            ("sibling in a component fill", ["Alt", "Mid"]),
            ("repoint in a fill copy", ["Al2", "Gon"]),
            ("alias through a component", ["Al2", "Ali"]),
        ]
    )
    func secondDelete(name: String, targets: [String]) throws {
        try expectDeletesKeepDrawings(Documents.deletion(name).json, targets)
    }
}
