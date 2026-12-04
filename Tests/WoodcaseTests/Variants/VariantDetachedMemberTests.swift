//
//  VariantDetachedMemberTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A variants set's member that is itself a `ref` keeps the axis values it was selected
/// by when it is detached: the copy stays a member of the set.
@MainActor
@Suite("Detaching a variant that is a ref")
struct VariantDetachedMemberTests {
    private static let json = #"""
    {"version":"2.26","children":[
     {"type":"frame","id":"base","reusable":true,"width":40,"height":20,"children":[
      {"type":"rectangle","id":"r","width":10,"height":10}]},
     {"type":"variants","id":"set01","reusable":{"s":["a"]},"children":[
      {"type":"ref","id":"va","ref":"base","reusable":{"s":"a"}}]},
     {"type":"ref","id":"plain","ref":"base","reusable":true}]}
    """#

    private static func replica(_ peer: String? = nil) throws -> EditableDocument {
        let seed = try PenParser.parse(Data(json.utf8))
        return if let peer {
            EditableDocument(from: seed, peerID: PeerID(rawValue: peer))
        } else {
            EditableDocument(from: seed)
        }
    }

    private static let axes = PenReusable.variantValues(["s": "a"])

    @Test("A detached variant keeps its axis values")
    func detachKeepsAxes() throws {
        let doc = try Self.replica()
        try doc.apply(.detachRef(.init(refNodeID: "va")))
        #expect(doc.nodes["va"]?.common.reusable == Self.axes)
        if case .frame? = doc.nodes["va"]?.kind {} else {
            Issue.record("va is not a frame copy")
        }
    }

    @Test("A detached plain component alias is still reusable")
    func plainStaysFlag() throws {
        let doc = try Self.replica()
        try doc.apply(.detachRef(.init(refNodeID: "plain")))
        #expect(doc.nodes["plain"]?.common.reusable == .flag(true))
    }

    @Test("Deleting the base detaches the variant keeping its axis values")
    func deleteKeepsAxes() throws {
        let doc = try Self.replica()
        try doc.apply(.deleteNode(.init(nodeID: "base", instances: .detach)))
        #expect(doc.nodes["va"]?.common.reusable == Self.axes)
    }

    @Test("Undo of the detach restores the bytes")
    func undoRestores() throws {
        let doc = try Self.replica()
        let before = try #require(String(data: PenParser.encodeForFile(doc.materialize()), encoding: .utf8))
        let op = EditOperation.detachRef(.init(refNodeID: "va"))
        let inverse = try doc.prepareInverse(of: op)
        try doc.apply(op)
        for step in inverse {
            try doc.apply(step)
        }
        #expect(try String(data: PenParser.encodeForFile(doc.materialize()), encoding: .utf8) == before)
    }

    @Test("A peer replaying the detach holds the same axis values")
    func peerConverges() throws {
        let a = try Self.replica("aaa")
        let b = try Self.replica("bbb")
        let op = EditOperation.detachRef(.init(refNodeID: "va"))
        #expect(try b.applyRemote(a.applyLocal(op)).isEmpty)
        #expect(b.nodes["va"]?.common.reusable == Self.axes)
    }
}
