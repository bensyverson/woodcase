//
//  RepointMoveOpenFindingTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Detaching deletes that still lose, strand or trip over what is written on a repointed
/// node: red probes from the review of bb27fce.
@MainActor
struct RepointMoveOpenFindingTests {
    private typealias Fixture = RepointDetachFixture

    private static let parts = """
    {"id": "Btn", "type": "frame", "reusable": true, "width": 80, "height": 40},
    {"id": "Alt", "type": "frame", "reusable": true, "width": 60, "height": 30},
    {"id": "Crd", "type": "frame", "reusable": true, "children": [{"id": "Nst", "type": "ref", "ref": "Btn"}]},
    {"id": "Box", "type": "frame", "reusable": true, "children": [
      {"id": "Hol", "type": "frame", "slot": [], "width": 200, "height": 80}]}
    """

    private static func file(_ body: String) -> String {
        "{\"version\": \"2.26\", \"children\": [\(body)]}"
    }

    /// Four repoints written over one another.
    private static let fourRepoints = file("""
    \(parts),
    {"id": "Mid", "type": "frame", "reusable": true, "children": [
      {"id": "Pla", "type": "ref", "ref": "Crd", "descendants": {"Nst": {"ref": "Alt"}}}]},
    {"id": "Que", "type": "frame", "reusable": true, "children": [
      {"id": "Pqq", "type": "ref", "ref": "Mid", "descendants": {"Pla/Nst": {"ref": "Btn", "height": 13}}}]},
    {"id": "Rrr", "type": "frame", "reusable": true, "children": [
      {"id": "Prr", "type": "ref", "ref": "Que", "descendants": {"Pqq/Pla/Nst": {"ref": "Alt", "height": 14}}}]},
    {"id": "Sss", "type": "frame", "reusable": true, "children": [
      {"id": "Pss", "type": "ref", "ref": "Rrr",
       "descendants": {"Prr/Pqq/Pla/Nst": {"ref": "Btn", "height": 15}}}]},
    {"id": "Usss", "type": "ref", "ref": "Sss", "descendants": {"Pss/Prr/Pqq/Pla/Nst": {"width": 62}}}
    """)

    /// `Hhh` repoints a `ref` a slot fill writes; an instance further out replaces that
    /// node with an instance of the component the fill's `ref` places.
    private static let replacementOverFillRef = file("""
    \(parts),
    {"id": "Bt2", "type": "frame", "reusable": true, "width": 40, "height": 20},
    {"id": "Pee", "type": "frame", "reusable": true, "children": [
      {"id": "Hst", "type": "ref", "ref": "Box", "descendants": {"Hol": {"children": [
        {"id": "Fff", "type": "ref", "ref": "Bt2"}]}}}]},
    {"id": "Wee", "type": "frame", "reusable": true, "children": [
      {"id": "Hhh", "type": "ref", "ref": "Pee", "descendants": {"Fff": {"ref": "Alt"}}}]},
    {"id": "Uwee", "type": "ref", "ref": "Wee", "descendants": {"Hhh/Hst/Fff":
      {"type": "ref", "id": "Rpl", "ref": "Bt2", "width": 44}}}
    """)

    /// The fill's `ref` and the component repointed at go in one delete.
    private static let fillRefAndTarget = file("""
    {"id": "Grp", "type": "frame", "children": [
      {"id": "Alt", "type": "frame", "reusable": true, "width": 60, "height": 30},
      {"id": "Bt2", "type": "frame", "reusable": true, "width": 40, "height": 20}]},
    {"id": "Box", "type": "frame", "reusable": true, "children": [
      {"id": "Hol", "type": "frame", "slot": [], "width": 80, "height": 30}]},
    {"id": "Pee", "type": "frame", "reusable": true, "children": [
      {"id": "Hst", "type": "ref", "ref": "Box", "descendants": {"Hol": {"children": [
        {"id": "Fff", "type": "ref", "ref": "Bt2"}]}}}]},
    {"id": "Wee", "type": "frame", "reusable": true, "children": [
      {"id": "Hhh", "type": "ref", "ref": "Pee", "descendants": {"Fff": {"ref": "Alt"}}}]},
    {"id": "Uwee", "type": "ref", "ref": "Wee", "descendants": {"Hhh/Hst/Fff": {"width": 15}}}
    """)

    /// The repoint comes back inside one detach's copy, written out because another
    /// detach of the same delete takes the `ref` it was written over.
    private static let twoDetaches = file("""
    {"id": "Alt", "type": "frame", "reusable": true, "width": 60, "height": 30},
    {"id": "Crd", "type": "frame", "reusable": true, "children": [{"id": "Nst", "type": "ref", "ref": "Btn"}]},
    {"id": "Grp", "type": "frame", "children": [
      {"id": "Btn", "type": "frame", "reusable": true, "width": 80, "height": 40},
      {"id": "Gon", "type": "frame", "reusable": true, "children": [
        {"id": "Hhh", "type": "ref", "ref": "Crd", "descendants": {"Nst": {"ref": "Alt"}}}]}]},
    {"id": "Www", "type": "frame", "reusable": true, "children": [{"id": "Sss", "type": "ref", "ref": "Gon"}]},
    {"id": "Uwww", "type": "ref", "ref": "Www", "descendants": {"Sss/Hhh/Nst": {"width": 21}}}
    """)

    /// A slot fill holds an instance of the component that goes beside a `ref` whose key
    /// the delete moves.
    private static let siblingInFill = file("""
    \(parts),
    {"id": "Mid", "type": "frame", "reusable": true, "children": [
      {"id": "Pla", "type": "ref", "ref": "Crd", "descendants": {"Nst": {"ref": "Alt"}}}]},
    {"id": "Ufil", "type": "ref", "ref": "Box", "descendants": {"Hol": {"children": [
      {"id": "Gn1", "type": "ref", "ref": "Alt"},
      {"id": "Mm1", "type": "ref", "ref": "Mid", "descendants": {"Pla/Nst": {"width": 35}}}]}}}
    """)

    /// The delete detaches an alias, which stays a component, and its copy holds a
    /// repoint at another component that goes.
    private static let aliasKeptAsComponent = file("""
    \(parts),
    {"id": "Grp", "type": "frame", "children": [
      {"id": "Gon", "type": "frame", "reusable": true, "children": [
        {"id": "Hhh", "type": "ref", "ref": "Crd", "descendants": {"Nst": {"ref": "Al2"}}}]},
      {"id": "Al2", "type": "frame", "reusable": true, "width": 9, "height": 9}]},
    {"id": "Ali", "type": "ref", "reusable": true, "ref": "Gon"},
    {"id": "Uali", "type": "ref", "ref": "Ali", "descendants": {"Hhh/Nst": {"width": 36}}}
    """)

    private func expectDeleteKeepsDrawings(_ json: String, _ target: String, collaborative: Bool) throws {
        let document = try Fixture.editable(json, collaborative: collaborative)
        let drawn = try Fixture.drawings(document)

        _ = try document.applyLocal(.deleteNode(.init(nodeID: target, instances: .detach)))

        try Fixture.expectSameDrawings(document, as: drawn)
    }

    @Test(
        "A delete through four repoints written over one another succeeds",
        .disabled("RD7QB1: a fill override is not keyed by the moves found while rekeying; it throws"),
        arguments: ["Alt", "Btn"], [false, true]
    )
    func fourDeep(target: String, collaborative: Bool) throws {
        try expectDeleteKeepsDrawings(Self.fourRepoints, target, collaborative: collaborative)
    }

    @Test(
        "A delete succeeds where an outer replacement sits over a repointed fill ref",
        .disabled("RD7QB1: a fill override is not keyed by the moves found while rekeying; it throws"),
        arguments: [false, true]
    )
    func overFillRef(collaborative: Bool) throws {
        try expectDeleteKeepsDrawings(Self.replacementOverFillRef, "Bt2", collaborative: collaborative)
    }

    @Test(
        "A delete of both a fill ref's component and the one repointed at it succeeds",
        .disabled("HaQIHB: a fill override is not keyed by the fill rekeys; it throws"),
        arguments: [false, true]
    )
    func bothGo(collaborative: Bool) throws {
        try expectDeleteKeepsDrawings(Self.fillRefAndTarget, "Grp", collaborative: collaborative)
    }

    @Test(
        "A repoint one detach's copy holds, written out by another's, moves outer keys",
        .disabled("hNutk5: rekeyingSubtrees drops the moves of repoints inside plan subtrees"),
        arguments: [false, true]
    )
    func acrossDetaches(collaborative: Bool) throws {
        try expectDeleteKeepsDrawings(Self.twoDetaches, "Grp", collaborative: collaborative)
    }

    @Test(
        "A fill detach keeps the keys moved in the rest of the fill",
        .disabled("6rhCat: the fill override, planned before the rekey, writes the old keys back"),
        arguments: [false, true]
    )
    func besideFillDetach(collaborative: Bool) throws {
        try expectDeleteKeepsDrawings(Self.siblingInFill, "Alt", collaborative: collaborative)
    }

    @Test(
        "A delete that detaches an alias moves its instances' keys on a repoint in the copy",
        .disabled("ssLo4p: a component-keeping detach outside every component records no moves"),
        arguments: [false, true]
    )
    func aliasKept(collaborative: Bool) throws {
        try expectDeleteKeepsDrawings(Self.aliasKeptAsComponent, "Grp", collaborative: collaborative)
    }
}
