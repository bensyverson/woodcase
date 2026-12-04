//
//  DetachFillIDReviewProbeTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Review probes of detach's fill-id renaming (7a52c00).
@MainActor
struct DetachFillIDReviewProbeTests {
    private typealias Fixture = RepointDetachFixture

    /// A component holding a fill, placed twice by another, which a page instance uses.
    private static let twiceInOneCopy = RepointMoveSiblingFixture.file("""
    {"id": "Cc", "type": "frame", "reusable": true, "children": [
      {"id": "Hst", "type": "ref", "ref": "Box", "descendants": {"Hol": {"children": [
        {"id": "Fil", "type": "ref", "ref": "Btn"}]}}}]},
    {"id": "Dd", "type": "frame", "reusable": true, "children": [
      {"id": "Ca", "type": "ref", "ref": "Cc"}, {"id": "Cb", "type": "ref", "ref": "Cc"}]},
    {"id": "Udd", "type": "ref", "ref": "Dd"}
    """)

    @Test("A plain detach of an instance placing a fill-holding component twice writes no id twice")
    func plainDetachTwiceInOneCopy() throws {
        let document = try Fixture.editable(Self.twiceInOneCopy)
        try document.apply(.detachRef(.init(refNodeID: "Udd")))
        let doubled = try Fixture.duplicateIDs(document)
        #expect(doubled.isEmpty, "\(doubled)")
    }

    @Test("A detaching delete whose copy places a fill-holding component twice writes no id twice")
    func deleteTwiceInOneCopy() throws {
        let document = try Fixture.editable(Self.twiceInOneCopy)
        try document.apply(.deleteNode(.init(nodeID: "Dd", instances: .detach)))
        let doubled = try Fixture.duplicateIDs(document)
        #expect(doubled.isEmpty, "\(doubled)")
    }

    @Test("One delete of two components, the copy of one expanding the other twice, writes no id twice", arguments: [false, true])
    func bothDeletedTogether(collaborative: Bool) throws {
        let document = try Fixture.editable(Self.twiceInOneCopy, collaborative: collaborative)
        let drawn = try Fixture.drawings(document)
        let plan = try EditPlanner.planDelete(
            nodeIDs: ["Dd", "Cc"], components: .detach, in: document, layout: PageVerbFixture.layout(document)
        )
        for operation in plan.operations {
            try document.apply(operation)
        }
        let doubled = try Fixture.duplicateIDs(document)
        #expect(doubled.isEmpty, "\(doubled)")
        try Fixture.expectSameDrawings(document, as: drawn)
    }

    /// A component whose fill holds two nodes, one a ref with its own override and a nested
    /// fill, keyed through by two page instances.
    private static let keyedFill = RepointMoveSiblingFixture.file("""
    {"id": "Gon", "type": "frame", "reusable": true, "width": 80, "height": 40, "children": [
      {"id": "Lbl", "type": "text", "content": "Default"}]},
    {"id": "Www", "type": "frame", "reusable": true, "children": [
      {"id": "Hst", "type": "ref", "ref": "Box", "descendants": {"Hol": {"children": [
        {"id": "Fil", "type": "ref", "ref": "Gon", "descendants": {"Lbl": {"content": "inner"}}},
        {"id": "Fi2", "type": "ref", "ref": "Box", "descendants": {"Hol": {"children": [
          {"id": "Fi3", "type": "ref", "ref": "Gon"}]}}}]}}}]},
    {"id": "Uw1", "type": "ref", "ref": "Www", "descendants": {"Fil/Lbl": {"content": "ONE"}, "Fi2/Fi3/Lbl": {"content": "deep1"}}},
    {"id": "Uw2", "type": "ref", "ref": "Www", "descendants": {"Fil/Lbl": {"content": "TWO"}, "Fi2/Fi3/Lbl": {"content": "deep2"}}}
    """)

    @Test("Detaching two keyed instances of a component holding fills keeps keys, ids and drawings", arguments: [false, true])
    func keyedFillDetaches(collaborative: Bool) throws {
        let document = try Fixture.editable(Self.keyedFill, collaborative: collaborative)
        let drawn = try Fixture.drawings(document, rootsNamed: { $0.hasPrefix("U") })
        try document.apply(.detachRef(.init(refNodeID: "Uw1")))
        try document.apply(.detachRef(.init(refNodeID: "Uw2")))
        let doubled = try Fixture.duplicateIDs(document)
        #expect(doubled.isEmpty, "\(doubled)")
        let findings = try DocumentLinter.findings(in: document)
        #expect(!findings.contains { $0.check == .overrideTargetNotFound }, "\(findings)")
        let now = try Fixture.drawings(document, rootsNamed: { _ in true })
        for (id, was) in drawn {
            #expect(now.values.contains(was), "\(id)")
        }
    }

    @Test("Deleting Www detaching, with two keyed instances, keeps keys, ids and drawings", arguments: [false, true])
    func keyedFillDeletes(collaborative: Bool) throws {
        let document = try Fixture.editable(Self.keyedFill, collaborative: collaborative)
        let drawn = try Fixture.drawings(document, rootsNamed: { $0.hasPrefix("U") })
        try document.apply(.deleteNode(.init(nodeID: "Www", instances: .detach)))
        let doubled = try Fixture.duplicateIDs(document)
        #expect(doubled.isEmpty, "\(doubled)")
        let findings = try DocumentLinter.findings(in: document)
        #expect(!findings.contains { $0.check == .overrideTargetNotFound }, "\(findings)")
        let now = try Fixture.drawings(document, rootsNamed: { _ in true })
        for (id, was) in drawn {
            #expect(now.values.contains(was), "\(id)")
        }
    }
}
