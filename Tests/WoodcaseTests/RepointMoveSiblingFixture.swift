//
//  RepointMoveSiblingFixture.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// The documents of ``RepointMoveSiblingTests``, with those of
/// ``RepointMoveOpenFindingTests``, by name.
@MainActor
enum RepointMoveSiblingFixture {
    struct Deletion: CustomTestStringConvertible {
        var testDescription: String
        var json: String
        var target: String
    }

    static let parts = """
    {"id": "Btn", "type": "frame", "reusable": true, "width": 80, "height": 40},
    {"id": "Crd", "type": "frame", "reusable": true, "children": [{"id": "Nst", "type": "ref", "ref": "Btn"}]},
    {"id": "Box", "type": "frame", "reusable": true, "children": [
      {"id": "Hol", "type": "frame", "slot": [], "width": 200, "height": 80}]}
    """

    static func file(_ body: String) -> String {
        "{\"version\": \"2.26\", \"children\": [\(parts), \(body)]}"
    }

    /// An alias that stays a component, whose copy holds a repoint at a component that
    /// goes; `uses` places it.
    static func alias(_ uses: String) -> String {
        file("""
        {"id": "Grp", "type": "frame", "children": [
          {"id": "Gon", "type": "frame", "reusable": true, "children": [
            {"id": "Hhh", "type": "ref", "ref": "Crd", "descendants": {"Nst": {"ref": "Al2"}}}]},
          {"id": "Al2", "type": "frame", "reusable": true, "width": 9, "height": 9}]},
        \(uses)
        """)
    }

    static let aliasThroughAComponent = alias("""
    {"id": "Ali", "type": "ref", "reusable": true, "ref": "Gon"},
    {"id": "Out", "type": "frame", "reusable": true, "children": [{"id": "Ppp", "type": "ref", "ref": "Ali"}]},
    {"id": "Uout", "type": "ref", "ref": "Out", "descendants": {"Ppp/Hhh/Nst": {"width": 37}}}
    """)

    static let aliasInsideAComponent = alias("""
    {"id": "Out", "type": "frame", "reusable": true, "children": [
      {"id": "Ali", "type": "ref", "reusable": true, "ref": "Gon"}]},
    {"id": "Uali", "type": "ref", "ref": "Ali", "descendants": {"Hhh/Nst": {"width": 38}}},
    {"id": "Uout", "type": "ref", "ref": "Out", "descendants": {"Ali/Hhh/Nst": {"width": 39}}}
    """)

    static let repointOverAnAlias = alias("""
    {"id": "Ali", "type": "ref", "reusable": true, "ref": "Gon"},
    {"id": "Uali", "type": "ref", "ref": "Ali", "descendants": {"Hhh/Nst": {"ref": "Btn", "height": 23}}}
    """)

    static let aliasInAnotherCopy = alias("""
    {"id": "Ali", "type": "ref", "reusable": true, "ref": "Gon"},
    {"id": "Gn2", "type": "frame", "reusable": true, "children": [
      {"id": "Ia2", "type": "ref", "ref": "Ali", "descendants": {"Hhh/Nst": {"width": 41}}}]},
    {"id": "Ug2", "type": "ref", "ref": "Gn2"}
    """)

    /// The repoint comes back inside one detach's copy, written out by another detach
    /// that runs before or after it, as the document orders their `ref`s.
    static func twoDetaches(crdFirst: Bool) -> String {
        let card = """
        {"id": "Crd", "type": "frame", "reusable": true, "children": [{"id": "Nst", "type": "ref", "ref": "Btn"}]}
        """
        let holder = """
        {"id": "Www", "type": "frame", "reusable": true, "children": [{"id": "Sss", "type": "ref", "ref": "Gon"}]}
        """
        return """
        {"version": "2.26", "children": [
          {"id": "Alt", "type": "frame", "reusable": true, "width": 60, "height": 30},
          \(crdFirst ? card : holder),
          {"id": "Grp", "type": "frame", "children": [
            {"id": "Btn", "type": "frame", "reusable": true, "width": 80, "height": 40},
            {"id": "Gon", "type": "frame", "reusable": true, "children": [
              {"id": "Hhh", "type": "ref", "ref": "Crd", "descendants": {"Nst": {"ref": "Alt"}}}]}]},
          \(crdFirst ? holder : card),
          {"id": "Uwww", "type": "ref", "ref": "Www", "descendants": {"Sss/Hhh/Nst": {"width": 21}}},
          {"id": "Out", "type": "frame", "reusable": true, "children": [{"id": "Ppp", "type": "ref", "ref": "Www"}]},
          {"id": "Uout", "type": "ref", "ref": "Out", "descendants": {"Ppp/Sss/Hhh/Nst": {"width": 22}}}
        ]}
        """
    }

    /// A slot fill inside a component holds an instance of a component that goes, whose
    /// copy holds a repoint at another that goes.
    static let repointInAFillCopy = file("""
    {"id": "Grp", "type": "frame", "children": [
      {"id": "Gon", "type": "frame", "reusable": true, "children": [
        {"id": "Hhh", "type": "ref", "ref": "Crd", "descendants": {"Nst": {"ref": "Al2"}}}]},
      {"id": "Al2", "type": "frame", "reusable": true, "width": 9, "height": 9}]},
    {"id": "Www", "type": "frame", "reusable": true, "children": [
      {"id": "Hst", "type": "ref", "ref": "Box", "descendants": {"Hol": {"children": [
        {"id": "Fil", "type": "ref", "ref": "Gon"}]}}}]},
    {"id": "Uwww", "type": "ref", "ref": "Www", "descendants": {"Fil/Hhh/Nst": {"width": 42}}}
    """)

    /// The same, the repoint written out because the component repointed away from goes.
    static let repointStrandedInAFillCopy = """
    {"version": "2.26", "children": [
      {"id": "Alt", "type": "frame", "reusable": true, "width": 60, "height": 30},
      {"id": "Crd", "type": "frame", "reusable": true, "children": [{"id": "Nst", "type": "ref", "ref": "Btn"}]},
      {"id": "Box", "type": "frame", "reusable": true, "children": [
        {"id": "Hol", "type": "frame", "slot": [], "width": 200, "height": 80}]},
      {"id": "Grp", "type": "frame", "children": [
        {"id": "Btn", "type": "frame", "reusable": true, "width": 80, "height": 40},
        {"id": "Gon", "type": "frame", "reusable": true, "children": [
          {"id": "Hhh", "type": "ref", "ref": "Crd", "descendants": {"Nst": {"ref": "Alt"}}}]}]},
      {"id": "Www", "type": "frame", "reusable": true, "children": [
        {"id": "Hst", "type": "ref", "ref": "Box", "descendants": {"Hol": {"children": [
          {"id": "Fil", "type": "ref", "ref": "Gon"}]}}}]},
      {"id": "Uwww", "type": "ref", "ref": "Www", "descendants": {"Fil/Hhh/Nst": {"width": 43}}}
    ]}
    """

    /// The repoint sits two detaches deep in a slot fill's copy, and a component placing
    /// the holder keys it too.
    static let repointDeepInAFillCopy = file("""
    {"id": "Grp", "type": "frame", "children": [
      {"id": "Gn0", "type": "frame", "reusable": true, "children": [
        {"id": "Hhh", "type": "ref", "ref": "Crd", "descendants": {"Nst": {"ref": "Al2"}}}]},
      {"id": "Gon", "type": "frame", "reusable": true, "children": [{"id": "Inr", "type": "ref", "ref": "Gn0"}]},
      {"id": "Al2", "type": "frame", "reusable": true, "width": 9, "height": 9}]},
    {"id": "Www", "type": "frame", "reusable": true, "children": [
      {"id": "Hst", "type": "ref", "ref": "Box", "descendants": {"Hol": {"children": [
        {"id": "Fil", "type": "ref", "ref": "Gon"}]}}}]},
    {"id": "Uwww", "type": "ref", "ref": "Www", "descendants": {"Fil/Inr/Hhh/Nst": {"width": 48}}},
    {"id": "Out", "type": "frame", "reusable": true, "children": [{"id": "Ppp", "type": "ref", "ref": "Www"}]},
    {"id": "Uout", "type": "ref", "ref": "Out", "descendants": {"Ppp/Hst/Fil/Inr/Hhh/Nst": {"width": 49}}}
    """)

    /// A fill detach beside a moved key, the fill written inside a component.
    static let siblingInAComponentFill = file("""
    {"id": "Alt", "type": "frame", "reusable": true, "width": 60, "height": 30},
    {"id": "Mid", "type": "frame", "reusable": true, "children": [
      {"id": "Pla", "type": "ref", "ref": "Crd", "descendants": {"Nst": {"ref": "Alt"}}}]},
    {"id": "Fil", "type": "frame", "reusable": true, "children": [
      {"id": "Bxx", "type": "ref", "ref": "Box", "descendants": {"Hol": {"children": [
        {"id": "Gn1", "type": "ref", "ref": "Alt"},
        {"id": "Mm1", "type": "ref", "ref": "Mid", "descendants": {"Pla/Nst": {"width": 44}}}]}}}]},
    {"id": "Ufil", "type": "ref", "ref": "Fil", "descendants": {"Mm1/Pla/Nst": {"height": 45}}}
    """)

    /// Instances on the first page, everything a delete touches on the second.
    static let acrossPages = """
    {"version": "2.26", "children": [
      {"type": "page", "id": "pg1", "name": "One", "children": [
        {"id": "Ufil", "type": "ref", "ref": "Box", "descendants": {"Hol": {"children": [
          {"id": "Gn1", "type": "ref", "ref": "Alt"},
          {"id": "Mm1", "type": "ref", "ref": "Mid", "descendants": {"Pla/Nst": {"width": 46}}}]}}},
        {"id": "Uali", "type": "ref", "ref": "Ali", "descendants": {"Hhh/Nst": {"width": 47}}}
      ]},
      {"type": "page", "id": "pg2", "name": "Two", "children": [
        \(parts),
        {"id": "Mid", "type": "frame", "reusable": true, "children": [
          {"id": "Pla", "type": "ref", "ref": "Crd", "descendants": {"Nst": {"ref": "Alt"}}}]},
        {"id": "Grp", "type": "frame", "children": [
          {"id": "Alt", "type": "frame", "reusable": true, "width": 60, "height": 30},
          {"id": "Gon", "type": "frame", "reusable": true, "children": [
            {"id": "Hhh", "type": "ref", "ref": "Crd", "descendants": {"Nst": {"ref": "Alt"}}}]}]},
        {"id": "Ali", "type": "ref", "reusable": true, "ref": "Gon"}
      ]}
    ]}
    """

    private typealias Probe = RepointMoveOpenFindingTests

    nonisolated static let siblingNames = [
        "alias through a component", "alias inside a component", "repoint over an alias",
        "alias in another copy", "two detaches, Crd first", "two detaches, holder first",
        "repoint in a fill copy", "repoint stranded in a fill copy", "repoint deep in a fill copy",
        "sibling in a component fill",
        "across pages",
    ]

    nonisolated static let probeNames = [
        "four repoints, Alt", "four repoints, Btn", "replacement over a fill ref", "fill ref and target",
        "two detaches", "sibling in a fill", "alias kept",
    ]

    static func deletion(_ name: String) -> Deletion {
        let all: [String: (String, String)] = [
            "alias through a component": (aliasThroughAComponent, "Grp"),
            "alias inside a component": (aliasInsideAComponent, "Grp"),
            "repoint over an alias": (repointOverAnAlias, "Grp"),
            "alias in another copy": (aliasInAnotherCopy, "Grp"),
            "two detaches, Crd first": (twoDetaches(crdFirst: true), "Grp"),
            "two detaches, holder first": (twoDetaches(crdFirst: false), "Grp"),
            "repoint in a fill copy": (repointInAFillCopy, "Grp"),
            "repoint stranded in a fill copy": (repointStrandedInAFillCopy, "Grp"),
            "repoint deep in a fill copy": (repointDeepInAFillCopy, "Grp"),
            "sibling in a component fill": (siblingInAComponentFill, "Alt"),
            "across pages": (acrossPages, "Grp"),
            "four repoints, Alt": (Probe.fourRepoints, "Alt"),
            "four repoints, Btn": (Probe.fourRepoints, "Btn"),
            "replacement over a fill ref": (Probe.replacementOverFillRef, "Bt2"),
            "fill ref and target": (Probe.fillRefAndTarget, "Grp"),
            "two detaches": (Probe.twoDetaches, "Grp"),
            "sibling in a fill": (Probe.siblingInFill, "Alt"),
            "alias kept": (Probe.aliasKeptAsComponent, "Grp"),
        ]
        let found = all[name] ?? ("", "")
        return Deletion(testDescription: name, json: found.0, target: found.1)
    }
}
