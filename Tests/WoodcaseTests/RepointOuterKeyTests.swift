//
//  RepointOuterKeyTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A repoint a detach writes out as a replacement is keyed by the replacement's own id,
/// so what instances further out write over the repointed node moves to Pen's key for
/// it: that id on an instance of the component holding the repoint, and the path to the
/// repointing `ref`, then that id, further out.
@MainActor
struct RepointOuterKeyTests {
    private typealias Fixture = RepointDetachFixture

    /// `Pla` repoints `Nst` inside `Mid`; `Mid`, `Out` and `Top` are placed around it.
    private static let nested = """
    {"version": "2.26", "children": [
      {"id": "Btn", "type": "frame", "reusable": true, "width": 80, "height": 40},
      {"id": "Alt", "type": "frame", "reusable": true, "width": 60, "height": 30},
      {"id": "Crd", "type": "frame", "reusable": true, "children": [{"id": "Nst", "type": "ref", "ref": "Btn"}]},
      {"id": "Mid", "type": "frame", "reusable": true, "children": [
        {"id": "Pla", "type": "ref", "ref": "Crd", "descendants": {"Nst": {"ref": "Alt"}}}]},
      {"id": "Umid", "type": "ref", "ref": "Mid", "descendants": {"Pla/Nst": {"width": 11}}},
      {"id": "Out", "type": "frame", "reusable": true, "children": [{"id": "Ppp", "type": "ref", "ref": "Mid"}]},
      {"id": "Uout", "type": "ref", "ref": "Out", "descendants": {"Ppp/Pla/Nst": {"width": 12}}},
      {"id": "Que", "type": "frame", "reusable": true, "children": [
        {"id": "Pqq", "type": "ref", "ref": "Mid", "descendants": {"Pla/Nst": {"ref": "Btn", "height": 13}}}]},
      {"id": "Uque", "type": "ref", "ref": "Que", "descendants": {"Pqq/Pla/Nst": {"width": 14}}}
    ]}
    """

    /// `Hhh` repoints a `ref` that the slot fill inside `Pee` writes.
    private static let filled = """
    {"version": "2.26", "children": [
      {"id": "Alt", "type": "frame", "reusable": true, "width": 60, "height": 30},
      {"id": "Box", "type": "frame", "reusable": true, "children": [
        {"id": "Hol", "type": "frame", "slot": [], "width": 80, "height": 30}]},
      {"id": "Bt2", "type": "frame", "reusable": true, "width": 40, "height": 20},
      {"id": "Pee", "type": "frame", "reusable": true, "children": [
        {"id": "Hst", "type": "ref", "ref": "Box", "descendants": {"Hol": {"children": [
          {"id": "Fff", "type": "ref", "ref": "Bt2"}]}}}]},
      {"id": "Wee", "type": "frame", "reusable": true, "children": [
        {"id": "Hhh", "type": "ref", "ref": "Pee", "descendants": {"Fff": {"ref": "Alt"}}}]},
      {"id": "Uwee", "type": "ref", "ref": "Wee", "descendants": {"Hhh/Hst/Fff": {"width": 15}}},
      {"id": "Out", "type": "frame", "reusable": true, "children": [{"id": "Ppp", "type": "ref", "ref": "Wee"}]},
      {"id": "Uout", "type": "ref", "ref": "Out", "descendants": {"Ppp/Hhh/Hst/Fff": {"width": 16}}}
    ]}
    """

    /// `Wrp`, written by a slot fill inside `Mid`, repoints its nested `ref`.
    private static let insideFill = """
    {"version": "2.26", "children": [
      {"id": "Btn", "type": "frame", "reusable": true, "width": 80, "height": 40},
      {"id": "Alt", "type": "frame", "reusable": true, "width": 60, "height": 30},
      {"id": "Crd", "type": "frame", "reusable": true, "children": [{"id": "Nst", "type": "ref", "ref": "Btn"}]},
      {"id": "Box", "type": "frame", "reusable": true, "children": [
        {"id": "Hol", "type": "frame", "slot": [], "width": 80, "height": 30}]},
      {"id": "Mid", "type": "frame", "reusable": true, "children": [
        {"id": "Bxx", "type": "ref", "ref": "Box", "descendants": {"Hol": {"children": [
          {"id": "Wrp", "type": "ref", "ref": "Crd", "descendants": {"Nst": {"ref": "Alt"}}}]}}}]},
      {"id": "Umid", "type": "ref", "ref": "Mid", "descendants": {"Wrp/Nst": {"width": 17}}}
    ]}
    """

    /// The repoint sits in a component that goes, and comes back inside the detach of an
    /// instance of it that `Www` holds.
    private static let expanded = """
    {"version": "2.26", "children": [
      {"id": "Btn", "type": "frame", "reusable": true, "width": 80, "height": 40},
      {"id": "Crd", "type": "frame", "reusable": true, "children": [{"id": "Nst", "type": "ref", "ref": "Btn"}]},
      {"id": "Grp", "type": "frame", "children": [
        {"id": "Alt", "type": "frame", "reusable": true, "width": 60, "height": 30},
        {"id": "Gon", "type": "frame", "reusable": true, "children": [
          {"id": "Hhh", "type": "ref", "ref": "Crd", "descendants": {"Nst": {"ref": "Alt"}}}]}]},
      {"id": "Www", "type": "frame", "reusable": true, "children": [{"id": "Sss", "type": "ref", "ref": "Gon"}]},
      {"id": "Uwww", "type": "ref", "ref": "Www", "descendants": {"Sss/Hhh/Nst": {"width": 21}}},
      {"id": "Out", "type": "frame", "reusable": true, "children": [{"id": "Ppp", "type": "ref", "ref": "Www"}]},
      {"id": "Uout", "type": "ref", "ref": "Out", "descendants": {"Ppp/Sss/Hhh/Nst": {"width": 22}}}
    ]}
    """

    /// `Wrp`, written by a slot fill that an alias component writes, repoints its nested
    /// `ref`.
    private static let insideAliasFill = """
    {"version": "2.26", "children": [
      {"id": "Btn", "type": "frame", "reusable": true, "width": 80, "height": 40},
      {"id": "Alt", "type": "frame", "reusable": true, "width": 60, "height": 30},
      {"id": "Crd", "type": "frame", "reusable": true, "children": [{"id": "Nst", "type": "ref", "ref": "Btn"}]},
      {"id": "Box", "type": "frame", "reusable": true, "children": [
        {"id": "Hol", "type": "frame", "slot": [], "width": 80, "height": 30}]},
      {"id": "Ali", "type": "ref", "reusable": true, "ref": "Box", "descendants": {"Hol": {"children": [
        {"id": "Wrp", "type": "ref", "ref": "Crd", "descendants": {"Nst": {"ref": "Alt"}}}]}}},
      {"id": "Uali", "type": "ref", "ref": "Ali", "descendants": {"Wrp/Nst": {"width": 18}}}
    ]}
    """

    private let author = Author(name: "ana", peerID: PeerID(rawValue: "peer-ana"))

    private static func keys(_ refID: String, in document: EditableDocument) -> [String] {
        guard case let .ref(data)? = document.nodes[refID]?.kind else { return [] }
        return (data.descendants ?? [:]).keys.sorted()
    }

    private static func replacementID(_ refID: String, in document: EditableDocument) throws -> String {
        guard case let .ref(data)? = document.nodes[refID]?.kind, data.descendants?.count == 1,
              case let .string(id)? = data.descendants?.values.first?.properties["id"]
        else {
            Issue.record("\(refID) holds no replacement")
            return ""
        }
        return id
    }

    private static func expectOuterKeys(_ document: EditableDocument) throws {
        let inner = try replacementID("Pla", in: document)
        let outer = try replacementID("Pqq", in: document)
        #expect(keys("Umid", in: document) == [inner])
        #expect(keys("Uout", in: document) == ["Ppp/Pla/\(inner)"])
        #expect(keys("Pqq", in: document) == [inner])
        #expect(keys("Uque", in: document) == [outer])
    }

    @Test("A detach moves outer keys on a repointed node to the replacement", arguments: [false, true])
    func detached(collaborative: Bool) throws {
        let document = try Fixture.editable(Self.nested, collaborative: collaborative)
        let drawn = try Fixture.drawings(document)

        _ = try document.applyLocal(.detachRef(.init(refNodeID: "Nst")))

        try Fixture.expectSameDrawings(document, as: drawn)
        try Self.expectOuterKeys(document)
    }

    @Test("A delete of the component repointed away from moves them too", arguments: [false, true])
    func previousDeleted(collaborative: Bool) throws {
        let json = Self.nested.replacingOccurrences(
            of: "{\"ref\": \"Btn\", \"height\": 13}", with: "{\"ref\": \"Alt\", \"height\": 13}"
        )
        let document = try Fixture.editable(json, collaborative: collaborative)
        let drawn = try Fixture.drawings(document)

        _ = try document.applyLocal(.deleteNode(.init(nodeID: "Btn", instances: .detach)))

        try Fixture.expectSameDrawings(document, as: drawn)
        try Self.expectOuterKeys(document)
    }

    @Test("A delete of the component repointed at moves them to the detached copy", arguments: [false, true])
    func targetDeleted(collaborative: Bool) throws {
        let document = try Fixture.editable(Self.nested, collaborative: collaborative)
        let drawn = try Fixture.drawings(document)

        _ = try document.applyLocal(.deleteNode(.init(nodeID: "Alt", instances: .detach)))

        try Fixture.expectSameDrawings(document, as: drawn)
        let copy = try Self.replacementID("Pla", in: document)
        #expect(Self.keys("Umid", in: document) == [copy])
        #expect(Self.keys("Uout", in: document) == ["Ppp/Pla/\(copy)"])
        // `Pqq`'s repoint has only a plain copy left to write over, so it is written
        // out too, and what is further out follows it.
        let outer = try Self.replacementID("Pqq", in: document)
        #expect(Self.keys("Pqq", in: document) == [copy])
        #expect(Self.keys("Uque", in: document) == [outer])
    }

    @Test("A delete moves an outer repoint over a repoint, both at the deleted component", arguments: [false, true])
    func bothRepointsDeleted(collaborative: Bool) throws {
        let json = Self.nested.replacingOccurrences(
            of: "{\"ref\": \"Btn\", \"height\": 13}", with: "{\"ref\": \"Alt\", \"height\": 13}"
        )
        let document = try Fixture.editable(json, collaborative: collaborative)
        let drawn = try Fixture.drawings(document)

        _ = try document.applyLocal(.deleteNode(.init(nodeID: "Alt", instances: .detach)))

        try Fixture.expectSameDrawings(document, as: drawn)
        let inner = try Self.replacementID("Pla", in: document)
        let outer = try Self.replacementID("Pqq", in: document)
        #expect(Self.keys("Pqq", in: document) == [inner])
        #expect(Self.keys("Uque", in: document) == [outer])
    }

    @Test("A repoint of a ref a slot fill writes moves the keys through the instance holding it", arguments: [
        false, true,
    ])
    func repointOfFillRef(collaborative: Bool) throws {
        let document = try Fixture.editable(Self.filled, collaborative: collaborative)
        let drawn = try Fixture.drawings(document)

        _ = try document.applyLocal(.deleteNode(.init(nodeID: "Bt2", instances: .detach)))

        try Fixture.expectSameDrawings(document, as: drawn)
        let replacement = try Self.replacementID("Hhh", in: document)
        #expect(Self.keys("Uwee", in: document) == [replacement])
        #expect(Self.keys("Uout", in: document) == ["Ppp/Hhh/Hst/\(replacement)"])
    }

    @Test("A repoint written inside a slot fill moves outer keys, whichever side is deleted", arguments: [
        "Btn", "Alt",
    ], [false, true])
    func repointInsideFill(deleted: String, collaborative: Bool) throws {
        let document = try Fixture.editable(Self.insideFill, collaborative: collaborative)
        let drawn = try Fixture.drawings(document)

        _ = try document.applyLocal(.deleteNode(.init(nodeID: deleted, instances: .detach)))

        try Fixture.expectSameDrawings(document, as: drawn)
        #expect(Self.keys("Umid", in: document) != ["Wrp/Nst"])
    }

    @Test("A repoint inside a slot fill an alias component writes moves its instances' keys", arguments: [
        "Nst", "Btn", "Alt",
    ], [false, true])
    func repointInsideAliasFill(target: String, collaborative: Bool) throws {
        let session = try DocumentSession(
            document: PenParser.parse(Data(Self.insideAliasFill.utf8)), author: author, collaborative: collaborative
        )
        let drawn = try Fixture.drawings(session.document)
        let before = try Fixture.encoded(session.document)
        let operation: EditOperation = target == "Nst"
            ? .detachRef(.init(refNodeID: target))
            : .deleteNode(.init(nodeID: target, instances: .detach))

        _ = try session.submit(.local(LocalEdit(operations: [operation])))

        try Fixture.expectSameDrawings(session.document, as: drawn)

        _ = try session.submit(.undo)

        #expect(try Fixture.encoded(session.document) == before)
    }

    @Test("A repoint a delete detaches inside another detach's copy moves outer keys", arguments: [false, true])
    func insideExpansion(collaborative: Bool) throws {
        let session = try DocumentSession(
            document: PenParser.parse(Data(Self.expanded.utf8)), author: author, collaborative: collaborative
        )
        let drawn = try Fixture.drawings(session.document)
        let before = try Fixture.encoded(session.document)
        let delete = EditOperation.deleteNode(.init(nodeID: "Grp", instances: .detach))

        _ = try session.submit(.local(LocalEdit(operations: [delete])))

        try Fixture.expectSameDrawings(session.document, as: drawn)

        _ = try session.submit(.undo)

        #expect(try Fixture.encoded(session.document) == before)
    }

    @Test("Undo restores the file and redo repeats the detach", arguments: [
        "Nst", "Alt",
    ], [false, true])
    func undoAndRedo(target: String, collaborative: Bool) throws {
        let session = try DocumentSession(
            document: PenParser.parse(Data(Self.nested.utf8)), author: author, collaborative: collaborative
        )
        let before = try Fixture.encoded(session.document)
        let operation: EditOperation = target == "Nst"
            ? .detachRef(.init(refNodeID: target))
            : .deleteNode(.init(nodeID: target, instances: .detach))
        let drawn = try Fixture.drawings(session.document)
        _ = try session.submit(.local(LocalEdit(operations: [operation])))
        try Fixture.expectSameDrawings(session.document, as: drawn)
        let after = try Fixture.encoded(session.document)

        let undone = try session.submit(.undo)

        #expect(undone.kept.isEmpty && undone.unrestored.isEmpty, "\(undone.kept) \(undone.unrestored)")
        #expect(try Fixture.encoded(session.document) == before)

        _ = try session.submit(.redo)

        #expect(try Fixture.encoded(session.document) == after)
    }

    @Test("A peer applying the operations holds the same file", arguments: ["Nst", "Alt", "Btn"])
    func replicasAgree(target: String) throws {
        let document = try PenParser.parse(Data(Self.nested.utf8))
        let ana = EditableDocument(from: document, peerID: PeerID(rawValue: "peer-ana"))
        let bob = EditableDocument(from: document, peerID: PeerID(rawValue: "peer-bob"))
        let drawn = try Fixture.drawings(ana)

        let operations = try ana.applyLocal(
            target == "Nst" ? .detachRef(.init(refNodeID: target)) : .deleteNode(.init(nodeID: target, instances: .detach))
        )
        let errors = bob.applyRemote(operations)

        #expect(errors.isEmpty, "\(errors)")
        try Fixture.expectSameDrawings(bob, as: drawn)
        #expect(try Fixture.encoded(bob) == Fixture.encoded(ana))
    }

    @Test("A delete that would move a locked instance's key to a detached repoint's copy is refused")
    func locked() throws {
        let document = try Fixture.editable(Self.nested)
        try document.apply(.setProperties(.init(
            nodeID: "Uout", properties: [PenMetadata.WoodcaseKey.locked.propertyPath: true]
        )))
        let operation = EditOperation.deleteNode(.init(nodeID: "Alt", instances: .detach))

        expectRefusal("nodeLocked") {
            try EditPlanner.refuseLockedWrites([operation], in: document)
        }
    }
}
