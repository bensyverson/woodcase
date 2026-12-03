//
//  FileStateGuardTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// The guards that judge an authored write — one through a variants set, or one that
/// makes a note reusable — do not judge a state another writer's file holds, or one a
/// session's own history returns to.
@MainActor
struct FileStateGuardTests {
    private typealias Fixture = PageMergeFixture

    private static let set = #"""
    {"type":"variants","id":"set","reusable":{"size":["small"]},"children":[
     {"type":"frame","id":"small","reusable":{"size":"small"},"width":40,"height":20}]}
    """#

    private static func document(ref members: String, note: String = "") throws -> EditableDocument {
        try Fixture.document(Fixture.page("pa", [
            set,
            Fixture.component("comp"),
            #"{"type":"ref","id":"inst",\#(members)}"#,
            #"{"type":"note","id":"memo"\#(note)}"#,
        ]))
    }

    private static func followed(
        _ base: EditableDocument, _ theirs: EditableDocument, ours edit: (DocumentSession) throws -> Void = { _ in }
    ) throws -> (DocumentSession, CommittedChange) {
        let session = DocumentSession(
            document: base.materialize(), author: Author(name: "ana", peerID: PeerID(rawValue: "ana")),
            file: URL(fileURLWithPath: "/tmp/session-guards.pen"), merger: .threeWay
        )
        try edit(session)
        let change = try session.submit(.file(theirs.materialize(), author: nil))
        return (session, change)
    }

    @Test("A file that writes overrides on a ref to a variants set is followed")
    func overridesOnAVariantsRef() throws {
        let base = try Self.document(ref: #""ref":"set""#)
        let theirs = try Self.document(ref: ##""ref":"set","fill":"#112233""##)

        let (session, change) = try Self.followed(base, theirs)

        #expect(change.conflicts.isEmpty)
        #expect(session.document.materialize() == theirs.materialize())
    }

    @Test("A file that points a variants ref elsewhere and writes its overrides is followed")
    func retargetAwayFromAVariantsSet() throws {
        let base = try Self.document(ref: #""ref":"set""#)
        let theirs = try Self.document(ref: ##""ref":"comp","fill":"#112233""##)

        let (session, _) = try Self.followed(base, theirs)

        #expect(session.document.materialize() == theirs.materialize())
    }

    @Test("A merge keeps both a local retarget onto a variants set and the file's overrides")
    func localRetargetOntoAVariantsSet() throws {
        let base = try Self.document(ref: #""ref":"comp""#)
        let theirs = try Self.document(ref: ##""ref":"comp","fill":"#112233""##)

        let (session, change) = try Self.followed(base, theirs) { session in
            try session.submit(.local(LocalEdit(operations: [
                .setProperties(EditOperation.SetProperties(nodeID: "inst", properties: ["kind.ref": "set"])),
            ])))
        }

        #expect(change.conflicts.isEmpty)
        #expect(try session.document.materialize() == (Self.document(ref: ##""ref":"set","fill":"#112233""##)).materialize())
    }

    @Test("A file that makes a note reusable is followed")
    func reusableNote() throws {
        let base = try Self.document(ref: #""ref":"comp""#)
        let theirs = try Self.document(ref: #""ref":"comp""#, note: #","reusable":true"#)

        let (session, _) = try Self.followed(base, theirs)

        #expect(session.document.materialize() == theirs.materialize())
    }

    @Test("Undo puts back the overrides a retarget onto a variants set dropped")
    func undoOfARetargetOntoAVariantsSet() throws {
        let base = try Self.document(ref: #""ref":"comp","descendants":{"gone":{"opacity":0.5}}"#)
        let session = DocumentSession(document: base.materialize(), author: Author(name: "ana", peerID: PeerID(rawValue: "ana")))
        try session.submit(.local(LocalEdit(operations: [.setProperties(EditOperation.SetProperties(
            nodeID: "inst", properties: ["kind.ref": "set", "kind.descendants": .null]
        ))])))

        try session.submit(.undo)

        #expect(session.document.materialize() == base.materialize())
    }

    @Test("An authored write through a variants set is still refused")
    func authoredWriteStillRefused() throws {
        let document = try Self.document(ref: #""ref":"set""#)
        #expect(throws: EditingError.variantSetUnsupported(refID: "inst", setID: "set")) {
            try document.apply(.setProperties(EditOperation.SetProperties(
                nodeID: "inst", properties: ["kind.rootOverrides": ["fill": "#112233"]]
            )))
        }
    }
}
