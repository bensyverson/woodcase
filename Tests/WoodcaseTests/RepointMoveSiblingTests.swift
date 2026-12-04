//
//  RepointMoveSiblingTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Detaching deletes where keys move on a repointed node in more roundabout ways: in
/// copies of other detaches, in slot fills, through components that stay components, and
/// across pages. Each keeps every drawing, undoes and redoes to the byte, and leaves a
/// peer with the same file.
@MainActor
struct RepointMoveSiblingTests {
    private typealias Fixture = RepointDetachFixture
    private typealias Documents = RepointMoveSiblingFixture

    private let author = Author(name: "ana", peerID: PeerID(rawValue: "peer-ana"))

    private static func strandedKeys(_ document: EditableDocument) throws -> [LintFinding] {
        try DocumentLinter.findings(in: document).filter { $0.check == .overrideTargetNotFound }
    }

    @Test(
        "A detaching delete keeps every drawing, and undoes and redoes to the byte",
        arguments: Documents.siblingNames + Documents.probeNames, [false, true]
    )
    func session(name: String, collaborative: Bool) throws {
        // Pages have no collaborative form here.
        guard !(collaborative && name == "across pages") else { return }
        let deletion = Documents.deletion(name)
        let session = try DocumentSession(
            document: PenParser.parse(Data(deletion.json.utf8)), author: author, collaborative: collaborative
        )
        #expect(try Self.strandedKeys(session.document).isEmpty)
        let drawn = try Fixture.drawings(session.document)
        let before = try Fixture.encoded(session.document)
        let delete = EditOperation.deleteNode(.init(nodeID: deletion.target, instances: .detach))

        _ = try session.submit(.local(LocalEdit(operations: [delete])))

        try Fixture.expectSameDrawings(session.document, as: drawn)
        let after = try Fixture.encoded(session.document)

        let undone = try session.submit(.undo)

        #expect(undone.kept.isEmpty && undone.unrestored.isEmpty, "\(undone.kept) \(undone.unrestored)")
        #expect(try Fixture.encoded(session.document) == before)

        _ = try session.submit(.redo)

        #expect(try Fixture.encoded(session.document) == after)
    }

    @Test(
        "A peer applying a detaching delete holds the same file",
        arguments: (Documents.siblingNames + Documents.probeNames).filter { $0 != "across pages" }
    )
    func replicas(name: String) throws {
        let deletion = Documents.deletion(name)
        let document = try PenParser.parse(Data(deletion.json.utf8))
        let ana = EditableDocument(from: document, peerID: PeerID(rawValue: "peer-ana"))
        let bob = EditableDocument(from: document, peerID: PeerID(rawValue: "peer-bob"))
        let drawn = try Fixture.drawings(ana)

        let operations = try ana.applyLocal(.deleteNode(.init(nodeID: deletion.target, instances: .detach)))
        let errors = bob.applyRemote(operations)

        #expect(errors.isEmpty, "\(errors)")
        try Fixture.expectSameDrawings(bob, as: drawn)
        #expect(try Fixture.encoded(bob) == Fixture.encoded(ana))
    }

    @Test("A page delete that detaches moves keys on repoints too, and undoes to the byte")
    func pageDelete() throws {
        let json = """
        {"version": "2.26", "children": [
          {"type": "page", "id": "pg1", "name": "One", "children": [
            \(Documents.parts),
            {"id": "Mid", "type": "frame", "reusable": true, "children": [
              {"id": "Pla", "type": "ref", "ref": "Crd", "descendants": {"Nst": {"ref": "Alt"}}}]},
            {"id": "Ufil", "type": "ref", "ref": "Box", "descendants": {"Hol": {"children": [
              {"id": "Gn1", "type": "ref", "ref": "Alt"},
              {"id": "Mm1", "type": "ref", "ref": "Mid", "descendants": {"Pla/Nst": {"width": 50}}}]}}}
          ]},
          {"type": "page", "id": "pg2", "name": "Two", "children": [
            {"id": "Alt", "type": "frame", "reusable": true, "width": 60, "height": 30}
          ]}
        ]}
        """
        let session = try DocumentSession(document: PenParser.parse(Data(json.utf8)), author: author)
        let drawn = try Fixture.drawings(session.document)
        let before = try Fixture.encoded(session.document)

        _ = try session.submit(.local(LocalEdit(operations: [
            .deletePage(.init(pageID: "pg2", instances: .detach)),
        ])))

        try Fixture.expectSameDrawings(session.document, as: drawn)
        let after = try Fixture.encoded(session.document)
        _ = try session.submit(.undo)
        #expect(try Fixture.encoded(session.document) == before)
        _ = try session.submit(.redo)
        #expect(try Fixture.encoded(session.document) == after)
    }
}
