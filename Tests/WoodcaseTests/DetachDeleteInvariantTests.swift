//
//  DetachDeleteInvariantTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// What must hold after any run of detaching deletes: every instance draws what it drew,
/// no key names nothing, no id is written twice, a peer applying the same operations holds
/// the same file, and undo restores the file byte for byte.
@MainActor
struct DetachDeleteInvariantTests {
    private typealias Fixture = RepointDetachFixture
    private typealias Documents = RepointMoveSiblingFixture

    private let author = Author(name: "ana", peerID: PeerID(rawValue: "peer-ana"))

    /// Deletes each target in turn, detaching, and expects every invariant, in a library
    /// document and a collaborative one.
    private func expectInvariants(_ json: String, _ targets: [String], collaborative: Bool) throws {
        let document = try Fixture.editable(json, collaborative: collaborative)
        let drawn = try Fixture.drawings(document)

        for target in targets {
            try document.apply(.deleteNode(.init(nodeID: target, instances: .detach)))
        }

        try Fixture.expectSameDrawings(document, as: drawn)
    }

    /// A peer applies the operations of each delete and holds the same file.
    private func expectReplicates(_ json: String, _ targets: [String]) throws {
        let parsed = try PenParser.parse(Data(json.utf8))
        let ana = EditableDocument(from: parsed, peerID: PeerID(rawValue: "peer-ana"))
        let bob = EditableDocument(from: parsed, peerID: PeerID(rawValue: "peer-bob"))

        for target in targets {
            let operations = try ana.applyLocal(.deleteNode(.init(nodeID: target, instances: .detach)))
            let errors = bob.applyRemote(operations)
            #expect(errors.isEmpty, "\(errors)")
        }

        #expect(try Fixture.encoded(bob) == Fixture.encoded(ana))
    }

    /// Undo of each delete, last first, restores the file as it stood before it.
    private func expectUndoes(_ json: String, _ targets: [String]) throws {
        let session = try DocumentSession(
            document: PenParser.parse(Data(json.utf8)), author: author, collaborative: false
        )
        var stood = try [Fixture.encoded(session.document)]
        for target in targets {
            let plan = try EditPlanner.planDelete(
                nodeIDs: [target], components: .detach, in: session.document,
                layout: PageVerbFixture.layout(session.document)
            )
            _ = try session.submit(.local(LocalEdit(operations: plan.operations)))
            try stood.append(Fixture.encoded(session.document))
        }

        for before in stood.dropLast().reversed() {
            let undone = try session.submit(.undo)
            #expect(undone.kept.isEmpty && undone.unrestored.isEmpty, "\(undone.kept) \(undone.unrestored)")
            #expect(try Fixture.encoded(session.document) == before)
        }
    }

    // MARK: - A key in a copy through a fill the same delete detaches (sQ3m7U)

    @Test("A key in a detach's copy follows a fill detached in the same delete", arguments: [false, true])
    func fillKeyInCopy(collaborative: Bool) throws {
        try expectInvariants(RepointDetachOpenProbeTests.fillKeyInACopy, ["Grp"], collaborative: collaborative)
    }

    @Test("A peer applying a delete that detaches a copy's fill holds the same file")
    func fillKeyInCopyReplicates() throws {
        try expectReplicates(RepointDetachOpenProbeTests.fillKeyInACopy, ["Grp"])
    }

    @Test("Undo restores the file a delete that detaches a copy's fill changed")
    func fillKeyInCopyUndoes() throws {
        try expectUndoes(RepointDetachOpenProbeTests.fillKeyInACopy, ["Grp"])
    }

    // MARK: - The ids in a copy's fills (dO6vz3)

    @Test("Detaching two instances of a component holding a slot fill writes no id twice", arguments: [false, true])
    func fillContentIDs(collaborative: Bool) throws {
        try expectInvariants(Documents.repointDeepInAFillCopy, ["Www"], collaborative: collaborative)
    }

    @Test("A plain detach of an instance whose component holds a slot fill writes no id twice")
    func plainDetachFillIDs() throws {
        let document = try Fixture.editable(Documents.repointDeepInAFillCopy)

        try document.apply(.detachRef(.init(refNodeID: "Uwww")))

        let doubled = try Fixture.duplicateIDs(document)
        #expect(doubled.isEmpty, "\(doubled)")
    }

    @Test("A peer applying a delete whose copies hold fills holds the same file")
    func fillContentIDsReplicates() throws {
        try expectReplicates(Documents.repointDeepInAFillCopy, ["Www"])
    }

    @Test("Undo restores the file a delete whose copies hold fills changed")
    func fillContentIDsUndoes() throws {
        try expectUndoes(Documents.repointDeepInAFillCopy, ["Www"])
    }

    // MARK: - A second detaching delete (DEm8OY)

    /// Each case: a document and the two components deleted, in order. The first leaves a
    /// replacement written in raw `descendants` JSON, or a repoint written out; the second
    /// copies or moves what holds it.
    nonisolated static let secondDeletes: [(name: String, targets: [String])] = [
        ("two detaches, Crd first", ["Alt", "Gon"]),
        ("sibling in a component fill", ["Alt", "Mid"]),
        ("repoint in a fill copy", ["Al2", "Gon"]),
        ("alias through a component", ["Al2", "Ali"]),
    ]

    @Test("A second detaching delete keeps every drawing, key and id", arguments: secondDeletes.map(\.name), [false, true])
    func secondDelete(name: String, collaborative: Bool) throws {
        let targets = try #require(Self.secondDeletes.first { $0.name == name }).targets
        try expectInvariants(Documents.deletion(name).json, targets, collaborative: collaborative)
    }

    @Test("A peer applying two detaching deletes holds the same file", arguments: secondDeletes.map(\.name))
    func secondDeleteReplicates(name: String) throws {
        let targets = try #require(Self.secondDeletes.first { $0.name == name }).targets
        try expectReplicates(Documents.deletion(name).json, targets)
    }

    @Test("Undo takes two detaching deletes back one at a time", arguments: secondDeletes.map(\.name))
    func secondDeleteUndoes(name: String) throws {
        let targets = try #require(Self.secondDeletes.first { $0.name == name }).targets
        try expectUndoes(Documents.deletion(name).json, targets)
    }

    @Test("A second delete that detaches a copy's replacement writes no id twice")
    func replacementIDs() throws {
        let document = try Fixture.editable(Documents.deletion("alias through a component").json)

        try document.apply(.deleteNode(.init(nodeID: "Al2", instances: .detach)))
        try document.apply(.deleteNode(.init(nodeID: "Ali", instances: .detach)))

        let doubled = try Fixture.duplicateIDs(document)
        #expect(doubled.isEmpty, "\(doubled)")
    }
}
