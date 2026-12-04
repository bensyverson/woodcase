//
//  DetachFuzzRegressionTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Two failures the detach-delete fuzz found (`WOODCASE_FUZZ_SEEDS`, ``DetachDeleteFuzzTests``),
/// each reduced to a document.
///
/// The first: a page instance repoints a nested `ref` that carries an override of its
/// own onto an alias of the component the delete removes, and the override was lost.
/// `K3` places `K0` as `N13x`, replacing `N1x` inside it. `U0` repoints `N13x` at `K1`, an
/// alias of `K0`; the replacement still draws through the repoint. Deleting `K0` detaches
/// `N13x` and `K1`. `K1` becomes a frame under new ids, and the replacement the repoint is
/// written out as has to key the carried override by the new id, so `N13x` is detached
/// before `K1` (``EditableDocument/detachOrder(of:)``).
@MainActor
struct DetachFuzzRegressionTests {
    private static let jsonA = #"""
    {"version": "2.26", "children": [
      {"id": "K0", "type": "frame", "reusable": true, "width": 50, "height": 30, "children": [
        {"id": "N1x", "type": "text", "content": "t0"}]},
      {"id": "K1", "type": "ref", "reusable": true, "ref": "K0"},
      {"id": "K3", "type": "frame", "reusable": true, "width": 50, "height": 30, "children": [
        {"id": "N13x", "type": "ref", "ref": "K0", "descendants": {
          "N1x": {"type": "frame", "id": "N14x", "width": 7, "height": 7}}}]},
      {"id": "U0", "type": "ref", "ref": "K3", "descendants": {"N13x": {"ref": "K1"}}}
    ]}
    """#

    private static let jsonB = #"""
    {"version": "2.26", "children": [
      {"id": "Box", "type": "frame", "reusable": true, "children": [
        {"id": "Hol", "type": "frame", "slot": [], "width": 100, "height": 40}]},
      {"id": "K1", "type": "frame", "reusable": true, "width": 50, "height": 30, "children": [
        {"id": "N3x", "type": "ref", "ref": "Box", "descendants": {"Hol": {"children": [
          {"id": "Fil", "type": "frame", "width": 50, "height": 30, "children": [
            {"id": "Leaf", "type": "text", "content": "t0"}]}]}}}]},
      {"id": "K4", "type": "frame", "reusable": true, "width": 50, "height": 30, "children": [
        {"id": "N22x", "type": "ref", "ref": "K1"},
        {"id": "N24x", "type": "ref", "ref": "K1"}]},
      {"id": "U3", "type": "ref", "ref": "K4", "descendants": {"N24x/N3x/Leaf": {"content": "O3"}}}
    ]}
    """#

    /// The second (seed 23221): `U3` overrides a leaf through `N24x`, a `K1` instance inside
    /// `K4`, and through the fill `N3x` writes. `K4` holds a second instance of `K1`, so the
    /// copy `N24x` becomes takes new ids for the fill's nodes, which the override-key
    /// resolver spells without the fill's frames; the key kept the written id and drew on
    /// the other copy.
    @Test("Deleting a component keeps a key through a fill reached through a nested instance")
    func keyThroughFill() throws {
        let document = try RepointDetachFixture.editable(Self.jsonB)
        let drawn = try RepointDetachFixture.drawings(document)
        try document.apply(.deleteNode(.init(nodeID: "K1", instances: .detach)))
        let now = try RepointDetachFixture.drawings(document)
        #expect(now == drawn)
    }

    @Test("Deleting the component an alias repoint rests on keeps the carried override")
    func carriedOverride() throws {
        let document = try RepointDetachFixture.editable(Self.jsonA)
        let drawn = try RepointDetachFixture.drawings(document)
        try document.apply(.deleteNode(.init(nodeID: "K0", instances: .detach)))
        let now = try RepointDetachFixture.drawings(document)
        #expect(now == drawn)
    }
}
