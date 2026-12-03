//
//  SessionAbandonmentTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A change that fails part-way leaves the document exactly as it was, even when taking
/// its operations back one by one would be refused.
@MainActor
struct SessionAbandonmentTests {
    private typealias Fixture = PageMergeFixture

    /// A merger that returns whatever operations the test names.
    private struct ScriptedMerger: DocumentMerger {
        let operations: [EditOperation]

        func merge(base _: EditableDocument, ours _: EditableDocument, theirs _: EditableDocument) -> MergeResult {
            MergeResult(operations: operations, conflicts: [], keepsLocalChanges: false)
        }
    }

    private static let ana = Author(name: "ana", peerID: PeerID(rawValue: "ana"))

    private static let missing = EditOperation.deleteNode(EditOperation.DeleteNode(nodeID: "missing"))

    /// An instance inserted before its component, so that deleting the component again
    /// while the instance stands is refused, then document entries, then a failure.
    private static var forwardInstance: [EditOperation] {
        [
            .insertNode(EditOperation.InsertNode(
                node: PenNode(id: "inst", common: PenNodeCommon(), kind: .ref(PenNode.RefData(ref: "comp"))),
                parentID: nil, pageID: nil
            )),
            .insertNode(EditOperation.InsertNode(
                node: PenNode(id: "comp", common: PenNodeCommon(reusable: true), kind: .frame(PenNode.FrameData(children: []))),
                parentID: nil, pageID: nil
            )),
            .addVariable(EditOperation.AddVariable(name: "gap", variable: PenVariable(type: .color, value: .simple(.string("#00ff00"))))),
            .setDocumentProperties(EditOperation.SetDocumentProperties(properties: ["fileToken": "abc"])),
            missing,
        ]
    }

    private static func document() throws -> PenDocument {
        try Fixture.document(Fixture.page("pa", [Fixture.rect("rect")])).materialize()
    }

    private static func session(collaborative: Bool = false, merger: (any DocumentMerger)? = nil) throws -> DocumentSession {
        try DocumentSession(
            document: document(), author: ana, file: URL(fileURLWithPath: "/tmp/session-abandon.pen"),
            collaborative: collaborative, merger: merger
        )
    }

    private static func expectUntouched(_ session: DocumentSession, _ before: PenDocument) {
        #expect(session.document.materialize() == before)
        #expect(session.document.documentRevision == EditableDocument(from: before).documentRevision)
        #expect(session.document.componentRegistry.isEmpty)
    }

    @Test("A file merge that fails after inserting an instance before its component restores the document")
    func failedMerge() throws {
        let session = try Self.session(merger: ScriptedMerger(operations: Self.forwardInstance))
        let before = session.document.materialize()
        _ = session.document.documentRevision

        #expect(throws: EditingError.nodeNotFound(id: "missing")) {
            try session.submit(.file(before, author: nil))
        }

        Self.expectUntouched(session, before)
        #expect(session.sequence == 0)
    }

    @Test("A local edit that fails after inserting an instance before its component restores the document", arguments: [false, true])
    func failedLocalEdit(collaborative: Bool) throws {
        let session = try Self.session(collaborative: collaborative)
        let before = session.document.materialize()
        let crdt = session.document.crdtDocument?.snapshot()
        // A shared session takes no document-level token write, so it fails sooner.
        let operations = collaborative ? Self.forwardInstance.filter(\.isNodeInsert) + [Self.missing] : Self.forwardInstance

        #expect(throws: EditingError.nodeNotFound(id: "missing")) {
            try session.submit(.local(LocalEdit(operations: operations)))
        }

        Self.expectUntouched(session, before)
        #expect(session.document.crdtDocument?.snapshot() == crdt)
        #expect(!session.canUndo)
    }

    @Test("A failed edit whose first step cannot be written back through the format's guards restores the document")
    func failedAfterLeavingAVariantsSetBehind() throws {
        let session = try DocumentSession(document: PageProofFixture.document(), author: Self.ana)
        let before = session.document.materialize()
        // Pointing an overriding ref at a variants set and dropping its overrides is
        // allowed; writing them back onto a ref that names the set is not.
        let retarget = EditOperation.setProperties(EditOperation.SetProperties(
            nodeID: "inst1", properties: ["kind.ref": "set01", "kind.descendants": .null]
        ))

        #expect(throws: EditingError.nodeNotFound(id: "missing")) {
            try session.submit(.local(LocalEdit(operations: [retarget, Self.missing])))
        }

        #expect(session.document.materialize() == before)
    }
}

private extension EditOperation {
    var isNodeInsert: Bool {
        if case .insertNode = self {
            true
        } else {
            false
        }
    }
}
