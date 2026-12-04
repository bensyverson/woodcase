//
//  DetachRepointReviewProbeTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Review probes of commit 1d70fb9's dead repoint key drop: it must keep a key the new
/// component draws through, and a detach must leave lint clean for other repoint shapes.
@MainActor
struct DetachRepointReviewProbeTests {
    private typealias Fixture = RepointDetachFixture

    /// The nested instance carries a key through a nested instance of the new component.
    nonisolated static let throughNested = """
    {"version": "2.26", "children": [
      {"id": "Btn", "type": "frame", "reusable": true, "width": 80, "height": 40, "children": [
        {"id": "Lbl", "type": "text", "content": "Default"}]},
      {"id": "Alt", "type": "frame", "reusable": true, "width": 60, "height": 30, "children": [
        {"id": "Inn", "type": "ref", "ref": "Btn"}]},
      {"id": "Hld", "type": "frame", "reusable": true, "width": 120, "height": 80, "children": [
        {"id": "Hst", "type": "ref", "ref": "Btn", "descendants": {"Lbl": {"content": "OWN"}}}]},
      {"id": "Mid", "type": "frame", "reusable": true, "width": 120, "height": 80, "children": [
        {"id": "Rpt", "type": "ref", "ref": "Hld", "descendants": {"Hst": {"ref": "Alt"}, "Hst/Inn/Lbl": {"content": "DEEP"}}}]},
      {"id": "Uri", "type": "ref", "ref": "Mid"}
    ]}
    """

    /// The nested instance's held key is written for the new component's nested instance.
    nonisolated static let heldThroughNested = """
    {"version": "2.26", "children": [
      {"id": "Btn", "type": "frame", "reusable": true, "width": 80, "height": 40, "children": [
        {"id": "Lbl", "type": "text", "content": "Default"}]},
      {"id": "Alt", "type": "frame", "reusable": true, "width": 60, "height": 30, "children": [
        {"id": "Inn", "type": "ref", "ref": "Btn"}]},
      {"id": "Hld", "type": "frame", "reusable": true, "width": 120, "height": 80, "children": [
        {"id": "Hst", "type": "ref", "ref": "Alt", "descendants": {"Inn/Lbl": {"content": "HELD"}}}]},
      {"id": "Mid", "type": "frame", "reusable": true, "width": 120, "height": 80, "children": [
        {"id": "Rpt", "type": "ref", "ref": "Hld", "descendants": {"Hst": {"ref": "Alt"}}}]},
      {"id": "Uri", "type": "ref", "ref": "Mid"}
    ]}
    """

    /// A repoint of a ref two levels down.
    nonisolated static let deepRepoint = """
    {"version": "2.26", "children": [
      {"id": "Btn", "type": "frame", "reusable": true, "width": 80, "height": 40, "children": [
        {"id": "Lbl", "type": "text", "content": "Default"}]},
      {"id": "Alt", "type": "frame", "reusable": true, "width": 60, "height": 30, "children": [
        {"id": "Txt", "type": "text", "content": "Other"}]},
      {"id": "Hld", "type": "frame", "reusable": true, "width": 120, "height": 80, "children": [
        {"id": "Hst", "type": "ref", "ref": "Btn", "descendants": {"Lbl": {"content": "OWN"}}}]},
      {"id": "Wrp", "type": "frame", "reusable": true, "width": 120, "height": 80, "children": [
        {"id": "Hs2", "type": "ref", "ref": "Hld"}]},
      {"id": "Mid", "type": "frame", "reusable": true, "width": 120, "height": 80, "children": [
        {"id": "Rpt", "type": "ref", "ref": "Wrp", "descendants": {"Hs2/Hst": {"ref": "Alt"}}}]},
      {"id": "Uri", "type": "ref", "ref": "Mid"}
    ]}
    """

    /// A variant-only repoint.
    nonisolated static let variantRepoint = """
    {"version": "2.26", "children": [
      {"id": "Set", "type": "variants", "reusable": {"size": ["small", "large"]}, "children": [
        {"id": "vS", "type": "frame", "reusable": {"size": "small"}, "width": 10, "height": 10, "children": [
          {"id": "SmT", "type": "text", "content": "s"}]},
        {"id": "vL", "type": "frame", "reusable": {"size": "large"}, "width": 20, "height": 20, "children": [
          {"id": "LgT", "type": "text", "content": "l"}]}]},
      {"id": "Hld", "type": "frame", "reusable": true, "width": 120, "height": 80, "children": [
        {"id": "Hst", "type": "ref", "ref": "Set", "variant": {"size": "small"}, "descendants": {"SmT": {"content": "OWN"}}}]},
      {"id": "Mid", "type": "frame", "reusable": true, "width": 120, "height": 80, "children": [
        {"id": "Rpt", "type": "ref", "ref": "Hld", "descendants": {"Hst": {"variant": {"size": "large"}}}}]},
      {"id": "Uri", "type": "ref", "ref": "Mid"}
    ]}
    """

    @Test(
        "A detach of a repointed ref's holder keeps drawings and leaves lint clean",
        arguments: [throughNested, heldThroughNested, deepRepoint], [false, true]
    )
    func detach(json: String, collaborative: Bool) throws {
        try Self.expectDetachClean(json, collaborative: collaborative)
    }

    @Test("A detach over a variant-only repoint leaves no key for the other variant", arguments: [false, true])
    func variantOnly(collaborative: Bool) {
        // Suspected, not fixed: a variant-only repoint carries keys across variants
        // (PenVariantKeyCarrier), so dropping them breaks VariantPenParityTests; the
        // detach copy still lints the old variant's key as override-target-not-found.
        withKnownIssue("review finding: variant-only repoint leaves a lint-stale key after detach") {
            try Self.expectDetachClean(Self.variantRepoint, collaborative: collaborative)
        }
    }

    private static func expectDetachClean(_ json: String, collaborative: Bool) throws {
        let document = try Fixture.editable(json, collaborative: collaborative)
        let drawn = try Fixture.drawings(document)
        let before = try DocumentLinter.findings(in: document).filter { $0.check == .overrideTargetNotFound }.count

        try document.apply(.deleteNode(.init(nodeID: "Hld", instances: .detach)))

        try Fixture.expectSameDrawings(document, as: drawn)
        let after = try DocumentLinter.findings(in: document).filter { $0.check == .overrideTargetNotFound }.count
        #expect(after <= before)
    }
}
