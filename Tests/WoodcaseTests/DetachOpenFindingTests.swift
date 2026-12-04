//
//  DetachOpenFindingTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Defects a review of the detach rekey confirmed and left open.
@MainActor
struct DetachOpenFindingTests {
    private static let json = """
    {"version": "2.26", "children": [
      {"id": "Btn", "type": "frame", "reusable": true, "width": 80, "height": 40, "children": [
        {"id": "Lbl", "type": "text", "content": "Default"}]},
      {"id": "Als", "type": "ref", "ref": "Btn", "reusable": true},
      {"id": "Crd", "type": "frame", "reusable": true, "width": 100, "height": 60, "children": [
        {"id": "Nst", "type": "ref", "ref": "Btn"}]},
      {"id": "Uals", "type": "ref", "ref": "Als", "descendants": {"Lbl": {"content": "DIRECT"}}},
      {"id": "Ucrd", "type": "ref", "ref": "Crd", "descendants": {"Nst/Lbl": {"content": "CUSTOM"}}}
    ]}
    """

    private func parsed() throws -> PenDocument {
        try PenParser.parse(Data(Self.json.utf8))
    }

    @Test(
        "A detach of a reusable ref that would rewrite a locked instance of it is refused",
        .disabled("review of 1701bc7: the lock rule does not ask which instances a component-keeping detach rekeys")
    )
    func lockedAliasInstance() throws {
        let document = try EditableDocument(from: parsed())
        try document.apply(.setProperties(.init(
            nodeID: "Uals", properties: [PenMetadata.WoodcaseKey.locked.propertyPath: true]
        )))

        expectRefusal("nodeLocked") {
            try EditPlanner.refuseLockedWrites([.detachRef(.init(refNodeID: "Als"))], in: document)
        }
    }

    @Test(
        "A detach keeps what an outer instance writes over a node a component's instance repoints",
        .disabled("review of 1701bc7: the replacement a repoint becomes takes its own id, which no outer key follows")
    )
    func overrideOnRepointedNode() throws {
        let document = try EditableDocument(from: PenParser.parse(Data("""
        {"version": "2.26", "children": [
          {"id": "Btn", "type": "frame", "reusable": true, "width": 80, "height": 40},
          {"id": "Alt", "type": "frame", "reusable": true, "width": 60, "height": 30},
          {"id": "Crd", "type": "frame", "reusable": true, "children": [{"id": "Nst", "type": "ref", "ref": "Btn"}]},
          {"id": "Mid", "type": "frame", "reusable": true, "children": [
            {"id": "Pla", "type": "ref", "ref": "Crd", "descendants": {"Nst": {"ref": "Alt"}}}]},
          {"id": "Umid", "type": "ref", "ref": "Mid", "descendants": {"Pla/Nst": {"width": 11}}}
        ]}
        """.utf8)))

        func widths() throws -> Int {
            let drawn = try String(
                decoding: PenParser.encodeCanonical(PenRefExpander.expand(document.materialize())), as: UTF8.self
            )
            return drawn.matches(of: /"width" ?: ?11\b/).count
        }
        let before = try widths()
        #expect(before > 0)

        try document.apply(.detachRef(.init(refNodeID: "Nst")))

        #expect(try widths() == before)
    }

    @Test(
        "An override a peer writes while the ref under it is detached reaches the copy",
        .disabled("review of 1701bc7: a peer's concurrent edit of a rekeyed key lands on the id the detach retired")
    )
    func concurrentOverride() throws {
        let ana = try EditableDocument(from: parsed(), peerID: PeerID(rawValue: "peer-ana"))
        let bob = try EditableDocument(from: parsed(), peerID: PeerID(rawValue: "peer-bob"))
        let detach = try ana.applyLocal(.detachRef(.init(refNodeID: "Nst")))
        let edit = try bob.applyLocal(.overrideDescendant(.init(
            refNodeID: "Ucrd", descendantID: "Nst/Lbl", properties: ["content": "BOB"]
        )))

        _ = ana.applyRemote(edit)
        _ = bob.applyRemote(detach)

        for replica in [ana, bob] {
            let drawn = try String(
                decoding: PenParser.encodeCanonical(PenRefExpander.expand(replica.materialize())), as: UTF8.self
            )
            #expect(drawn.contains("BOB"))
        }
    }
}
