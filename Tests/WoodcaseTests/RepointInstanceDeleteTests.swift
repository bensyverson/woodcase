//
//  RepointInstanceDeleteTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A `descendants` entry that repoints a nested `ref` at a component is an instance of
/// that component: every delete counts it, and refuses, detaches or moves for it.
@MainActor
struct RepointInstanceDeleteTests {
    private typealias Fixture = RepointDetachFixture

    private static let addresses: Set<String> = ["Uswp/Nst", "Sw2/Nst", "Ufil/Wrp/Nst", "Udp/Pla/Nst"]

    private let author = Author(name: "ana", peerID: PeerID(rawValue: "peer-ana"))

    @Test("A repoint is listed among a component's instances")
    func listed() throws {
        let document = try Fixture.editable(Fixture.onlyRepointed)

        #expect(Set(document.instanceIDsInFills(ofComponent: "Alt")) == Self.addresses)
        #expect(document.instancesInFills(ofComponent: "Alt").allSatisfy { $0.placement == .repoint })
        #expect(Set(document.strandedInstances(deleting: ["Alt"])) == Self.addresses)
    }

    @Test("A delete that may not detach refuses, naming the repoints", arguments: [false, true])
    func refused(collaborative: Bool) throws {
        let document = try Fixture.editable(Fixture.onlyRepointed, collaborative: collaborative)
        let before = try Fixture.encoded(document)

        let error = #expect(throws: EditingError.self) {
            _ = try document.applyLocal(.deleteNode(.init(nodeID: "Alt")))
        }

        guard case let .componentHasInstances(componentID, instanceIDs)? = error else {
            Issue.record("\(String(describing: error))")
            return
        }
        #expect(componentID == "Alt")
        #expect(Set(instanceIDs) == Self.addresses)
        #expect(try Fixture.encoded(document) == before)
    }

    @Test("A detaching delete keeps what every repointing instance draws", arguments: [false, true])
    func detached(collaborative: Bool) throws {
        let document = try Fixture.editable(Fixture.onlyRepointed, collaborative: collaborative)
        let drawn = try Fixture.drawings(document)

        _ = try document.applyLocal(.deleteNode(.init(nodeID: "Alt", instances: .detach)))

        try Fixture.expectSameDrawings(document, as: drawn)
        #expect(try !(Fixture.encoded(document)).contains("\"Alt\""))
    }

    @Test("A peer applying the delete's operations holds the same file")
    func replicasAgree() throws {
        let document = try PenParser.parse(Data(Fixture.onlyRepointed.utf8))
        let ana = EditableDocument(from: document, peerID: PeerID(rawValue: "peer-ana"))
        let bob = EditableDocument(from: document, peerID: PeerID(rawValue: "peer-bob"))

        let operations = try ana.applyLocal(.deleteNode(.init(nodeID: "Alt", instances: .detach)))
        let errors = bob.applyRemote(operations)

        #expect(errors.isEmpty, "\(errors)")
        #expect(try Fixture.encoded(bob) == Fixture.encoded(ana))
    }

    @Test("Undo restores the file and redo repeats the delete", arguments: [false, true])
    func undoAndRedo(collaborative: Bool) throws {
        let document = try PenParser.parse(Data(Fixture.onlyRepointed.utf8))
        let session = DocumentSession(document: document, author: author, collaborative: collaborative)
        let before = try Fixture.encoded(session.document)
        let drawn = try Fixture.drawings(session.document)
        let plan = try EditPlanner.planDelete(
            nodeIDs: ["Alt"], components: .detach, in: session.document,
            layout: PageVerbFixture.layout(session.document)
        )
        _ = try session.submit(.local(LocalEdit(operations: plan.operations)))
        try Fixture.expectSameDrawings(session.document, as: drawn)
        let after = try Fixture.encoded(session.document)

        let undone = try session.submit(.undo)

        #expect(undone.kept.isEmpty && undone.unrestored.isEmpty, "\(undone.kept) \(undone.unrestored)")
        #expect(try Fixture.encoded(session.document) == before)

        _ = try session.submit(.redo)

        #expect(try Fixture.encoded(session.document) == after)
    }

    @Test("A delete under move takes a repointed-at component out of its way")
    func moved() throws {
        let json = Fixture.onlyRepointed.replacingOccurrences(
            of: "{\"id\": \"Alt\",",
            with: "{\"id\": \"Brd\", \"type\": \"frame\", \"width\": 300, \"height\": 300, \"children\": [{\"id\": \"Alt\","
        ).replacingOccurrences(of: "\"Other\", \"fill\": \"#000000\"}]},", with: "\"Other\", \"fill\": \"#000000\"}]}]},")
        let document = try Fixture.editable(json)
        let drawn = try Fixture.drawings(document)
        let plan = try EditPlanner.planDelete(
            nodeIDs: ["Brd"], components: .move, in: document, layout: PageVerbFixture.layout(document)
        )
        #expect(plan.movedComponentIDs == ["Alt"])

        for operation in plan.operations {
            try document.apply(operation)
        }

        try Fixture.expectSameDrawings(document, as: drawn, movedComponent: true)
    }

    @Test("A page delete refuses, detaches or moves for a repoint on another page", arguments: [
        ComponentDisposition.refuse, .detach, .move,
    ])
    func pageDelete(disposition: ComponentDisposition) throws {
        let json = """
        {"version": "2.26", "children": [
          {"type": "page", "id": "pg1", "name": "one", "children": [
            {"id": "Btn", "type": "frame", "reusable": true, "width": 80, "height": 40},
            {"id": "Crd", "type": "frame", "reusable": true, "width": 100, "height": 60, "children": [
              {"id": "Nst", "type": "ref", "ref": "Btn"}]},
            {"id": "Uswp", "type": "ref", "ref": "Crd", "descendants": {"Nst": {"ref": "Alt"}}}]},
          {"type": "page", "id": "pg2", "name": "two", "children": [
            {"id": "Alt", "type": "frame", "reusable": true, "width": 60, "height": 30, "children": [
              {"id": "Txt", "type": "text", "content": "Other"}]}]}]}
        """
        let document = try Fixture.editable(json)
        let drawn = try Fixture.drawings(document)
        #expect(document.strandedInstances(deletingPage: "pg2") == ["Uswp/Nst"])
        let plan = try EditPlanner.planDeletePage(
            "pg2", components: disposition, in: document, layout: PageVerbFixture.layout(document)
        )

        if disposition == .refuse {
            #expect(throws: EditingError.self) {
                for operation in plan.operations {
                    try document.apply(operation)
                }
            }
            return
        }
        for operation in plan.operations {
            try document.apply(operation)
        }

        try Fixture.expectSameDrawings(document, as: drawn, movedComponent: disposition == .move)
    }
}
