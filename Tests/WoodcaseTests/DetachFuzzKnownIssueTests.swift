//
//  DetachFuzzKnownIssueTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Known failures the detach-delete fuzz found (`WOODCASE_FUZZ_SEEDS`, ``DetachDeleteFuzzTests``),
/// each reduced to a document and pinned with `withKnownIssue`: the test fails once the bug
/// is fixed, and then loses its wrapper and the generator its exclusion.
///
/// The first (seed 5 of the grown generator): a page instance repoints a nested `ref` that carries an override of
/// its own onto an alias of the component the delete removes, and the override is lost.
///
/// `K3` places `K0` as `N13x`, replacing `N1x` inside it. `U0` repoints `N13x` at `K1`, an
/// alias of `K0`; the replacement still draws through the repoint. Deleting `K0` detaches
/// `N13x` and `K1` in one run: `K1` becomes a frame under new ids, but the repoint, written
/// out as a replacement in the same run, still keys the replacement `N1x`, which names
/// nothing in the copy. The generator leaves such repoints out (`bareRefs`).
@MainActor
struct DetachFuzzKnownIssueTests {
    private static let json = #"""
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

    private static let throughFillJSON = #"""
    {"version": "2.26", "children": [
      {"id": "Box", "type": "frame", "reusable": true, "children": [
        {"id": "Hol", "type": "frame", "slot": [], "width": 100, "height": 40}]},
      {"id": "K0", "type": "frame", "reusable": true, "width": 50, "height": 30, "children": [
        {"id": "N1x", "type": "text", "content": "t0"}]},
      {"id": "K1", "type": "frame", "reusable": true, "width": 50, "height": 30, "children": [
        {"id": "N3x", "type": "ref", "ref": "Box", "descendants": {"Hol": {"children": [
          {"id": "N4x", "type": "ref", "ref": "K0"}]}}}]},
      {"id": "K4", "type": "frame", "reusable": true, "width": 50, "height": 30, "children": [
        {"id": "N24x", "type": "ref", "ref": "K1"}]},
      {"id": "U2", "type": "ref", "ref": "K1"},
      {"id": "U3", "type": "ref", "ref": "K4", "descendants": {"N24x/N3x/N4x/N1x": {"content": "O3"}}}
    ]}
    """#

    /// The second (seed 23221): `U3` overrides a leaf through `N24x`, a `K1` instance inside
    /// `K4`, and through the fill `N3x` writes. Deleting `K1` detaches `N24x` and `U2`, the
    /// page instance of `K1`; the key that reached the leaf through `N24x` is not moved to
    /// the copy, and the override stops applying. Without `U2` it holds.
    @Test("Deleting a component keeps a key through a fill reached through a nested instance")
    func keyThroughFill() throws {
        let document = try RepointDetachFixture.editable(Self.throughFillJSON)
        let drawn = try RepointDetachFixture.drawings(document)
        try document.apply(.deleteNode(.init(nodeID: "K1", instances: .detach)))
        let now = try RepointDetachFixture.drawings(document)
        withKnownIssue("lYl1tC: the key through N24x's fill is not moved to the detached copy") {
            #expect(now == drawn)
        }
    }

    @Test("Deleting the component an alias repoint rests on keeps the carried override")
    func carriedOverride() throws {
        let document = try RepointDetachFixture.editable(Self.json)
        let drawn = try RepointDetachFixture.drawings(document)
        try document.apply(.deleteNode(.init(nodeID: "K0", instances: .detach)))
        let now = try RepointDetachFixture.drawings(document)
        withKnownIssue("YI7QKQ: the repoint's replacement keeps a key the alias's copy no longer holds") {
            #expect(now == drawn)
        }
    }
}
