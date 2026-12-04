//
//  DetachRekeyScopeTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// The keys a detach moves are those that reach the detached `ref`, and each of them:
/// one into a replacement the `ref` writes follows it, and one of an instance that
/// cannot reach the `ref` stays, whatever ids it spells.
@MainActor
struct DetachRekeyScopeTests {
    private typealias Fixture = RepointDetachFixture

    private static let replacement = """
    {"version": "2.26", "children": [
      {"id": "Alt", "type": "frame", "reusable": true, "width": 60, "height": 30, "children": [
        {"id": "Txt", "type": "text", "content": "Other"}]},
      {"id": "Two", "type": "frame", "reusable": true, "children": [
        {"id": "Aaa", "type": "rectangle", "width": 4, "height": 4}]},
      {"id": "Pee", "type": "frame", "reusable": true, "children": [
        {"id": "Bbi", "type": "ref", "ref": "Two",
         "descendants": {"Aaa": {"id": "Rep", "type": "ref", "ref": "Alt"}}}]},
      {"id": "Upee", "type": "ref", "ref": "Pee",
       "descendants": {"Rep": {"width": 21}, "Rep/Txt": {"content": "NEAR"}}},
      {"id": "Que", "type": "frame", "reusable": true, "children": [{"id": "Pii", "type": "ref", "ref": "Pee"}]},
      {"id": "Uque", "type": "ref", "ref": "Que", "descendants": {"Pii/Bbi/Rep/Txt": {"content": "FAR"}}}
    ]}
    """

    private static let twins = """
    {"version": "2.26", "children": [
      {"id": "Box", "type": "frame", "reusable": true, "width": 80, "height": 30, "children": [
        {"id": "Hol", "type": "frame", "slot": [], "width": 80, "height": 30}]},
      {"id": "Pee", "type": "frame", "reusable": true, "children": [
        {"id": "Own", "type": "ref", "ref": "Box", "descendants": {"Hol": {"children": [
          {"id": "Min", "type": "rectangle", "width": 5, "height": 5}]}}}]},
      {"id": "Pe2", "type": "frame", "reusable": true, "children": [
        {"id": "Ow2", "type": "ref", "ref": "Box", "descendants": {"Hol": {"children": [
          {"id": "Min", "type": "rectangle", "width": 5, "height": 5}]}}}]},
      {"id": "Upee", "type": "ref", "ref": "Pee", "descendants": {"Min": {"width": 3}}},
      {"id": "Upe2", "type": "ref", "ref": "Pe2", "descendants": {"Min": {"width": 4}}}
    ]}
    """

    @Test("A key into a replacement follows the detach of the ref that writes it", arguments: [false, true])
    func replacementContent(deleting: Bool) throws {
        let document = try Fixture.editable(Self.replacement)
        let drawn = try Fixture.drawings(document)

        try document.apply(
            deleting ? .deleteNode(.init(nodeID: "Two", instances: .detach)) : .detachRef(.init(refNodeID: "Bbi"))
        )

        try Fixture.expectSameDrawings(document, as: drawn)
    }

    @Test("An instance that cannot reach the detached ref keeps its keys", arguments: [false, true])
    func unrelatedInstance(collaborative: Bool) throws {
        let document = try Fixture.editable(Self.twins, collaborative: collaborative)
        let drawn = try Fixture.drawings(document)

        _ = try document.applyLocal(.detachRef(.init(refNodeID: "Own")))

        try Fixture.expectSameDrawings(document, as: drawn)
    }
}
