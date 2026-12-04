//
//  DetachRepointOwnKeysTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A detach over an instance that repoints a nested one which carries its own
/// `descendants` key (leaf 4HsM1s, seed 20696 of ``DetachDeleteFuzzTests``): the repoint
/// replaces the nested instance, so the keys it carried must not outlive it.
@MainActor
struct DetachRepointOwnKeysTests {
    private typealias Fixture = RepointDetachFixture

    /// `Mid` places `Hld`, which holds `Hst` (a `Box` with a slot fill) and repoints
    /// `Hst` to `Alt`; the page draws `Uri` through it.
    nonisolated static let fillRepointed = """
    {"version": "2.26", "children": [
      {"id": "Alt", "type": "frame", "reusable": true, "width": 60, "height": 30, "children": [
        {"id": "Txt", "type": "text", "content": "Other"}]},
      {"id": "Box", "type": "frame", "reusable": true, "children": [
        {"id": "Hol", "type": "frame", "slot": [], "width": 100, "height": 40}]},
      {"id": "Hld", "type": "frame", "reusable": true, "width": 120, "height": 80, "children": [
        {"id": "Hst", "type": "ref", "ref": "Box", "descendants": {"Hol": {"children": [
          {"id": "Fil", "type": "ref", "ref": "Alt"}]}}}]},
      {"id": "Grp", "type": "frame", "children": [
        {"id": "Mid", "type": "frame", "reusable": true, "width": 120, "height": 80, "children": [
          {"id": "Rpt", "type": "ref", "ref": "Hld", "descendants": {"Hst": {"ref": "Alt"}}}]}]},
      {"id": "Uri", "type": "ref", "ref": "Mid"}
    ]}
    """

    /// The same, where the nested instance carries a property key of its own.
    nonisolated static let propertyRepointed = """
    {"version": "2.26", "children": [
      {"id": "Alt", "type": "frame", "reusable": true, "width": 60, "height": 30, "children": [
        {"id": "Txt", "type": "text", "content": "Other"}]},
      {"id": "Btn", "type": "frame", "reusable": true, "width": 80, "height": 40, "children": [
        {"id": "Lbl", "type": "text", "content": "Default"}]},
      {"id": "Hld", "type": "frame", "reusable": true, "width": 120, "height": 80, "children": [
        {"id": "Hst", "type": "ref", "ref": "Btn", "descendants": {"Lbl": {"content": "OWN"}}}]},
      {"id": "Grp", "type": "frame", "children": [
        {"id": "Mid", "type": "frame", "reusable": true, "width": 120, "height": 80, "children": [
          {"id": "Rpt", "type": "ref", "ref": "Hld", "descendants": {"Hst": {"ref": "Alt"}}}]}]},
      {"id": "Uri", "type": "ref", "ref": "Mid"}
    ]}
    """

    @Test(
        "Detaching a component whose instance a repoint replaces leaves no stale key",
        arguments: [fillRepointed, propertyRepointed], [false, true]
    )
    func repointOverOwnKeys(json: String, collaborative: Bool) throws {
        let document = try Fixture.editable(json, collaborative: collaborative)
        let drawn = try Fixture.drawings(document)
        #expect(try DocumentLinter.findings(in: document).filter { $0.check == .overrideTargetNotFound }.isEmpty)

        try document.apply(.deleteNode(.init(nodeID: "Hld", instances: .detach)))

        try Fixture.expectSameDrawings(document, as: drawn)
    }
}
