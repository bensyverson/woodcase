//
//  DroppedKeyDeleteReplayTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A detaching delete leaves an instance under a dropped spelling in the file, so every
/// later path that repeats or finishes that delete has to get past it too.
struct DroppedKeyDeleteReplayTests {
    private static let json = """
    {"version": "2.21", "children": [
      {"id": "Kay", "name": "Kay", "type": "frame", "reusable": true, "width": 20, "height": 20},
      {"id": "Box", "name": "Box", "type": "frame", "reusable": true, "width": 80, "height": 30, "children": [
        {"id": "Hole", "name": "Hole", "type": "frame", "slot": [], "width": 80, "height": 30}]},
      {"id": "Outer", "name": "Outer", "type": "frame", "reusable": true, "width": 80, "height": 30, "children": [
        {"id": "Mid", "name": "Mid", "type": "ref", "ref": "Box"}]},
      {"id": "Use", "name": "Use", "type": "ref", "ref": "Outer", "descendants":
        {"Mid/Nope/Hole": {"children": [{"id": "Kin", "type": "ref", "ref": "Kay"}]}}},
      {"id": "Other", "name": "Other", "type": "ref", "ref": "Kay"}
    ]}
    """

    private let author = Author(name: "ana", peerID: PeerID(rawValue: "peer-ana"))

    private func parsed() throws -> PenDocument {
        try PenParser.parse(Data(Self.json.utf8))
    }

    private func removal(in document: EditableDocument) throws -> [EditOperation] {
        try BatchApplier.plan(
            .rm(BatchOperation.RemoveOp(target: #require(NodeAddress("Kay")), components: .detach)),
            in: document, tags: [:]
        ).operations
    }

    @Test("A collaborative detaching delete beside a dropped fill lands whole")
    func collaborativeDirectDelete() throws {
        let doc = try EditableDocument(from: parsed(), peerID: author.peerID)

        let operations = try doc.applyLocal(.deleteNode(.init(nodeID: "Kay", instances: .detach)))

        #expect(doc.nodes["Kay"] == nil)
        #expect(try descendants(of: "Use", in: doc) == descendants(of: "Use", in: EditableDocument(from: parsed())))

        let peer = try EditableDocument(from: parsed(), peerID: PeerID(rawValue: "peer-bo"))
        #expect(peer.applyRemote(operations).isEmpty)
        #expect(peer.nodes["Kay"] == nil)
        #expect(descendants(of: "Use", in: peer) == descendants(of: "Use", in: doc))
    }

    @Test("A merge folds in a detaching delete made beside a dropped fill")
    func mergeReplay() throws {
        let base = try EditableDocument(from: parsed())
        let ours = try EditableDocument(from: parsed())
        let theirs = try EditableDocument(from: parsed())
        for operation in try removal(in: theirs) {
            try theirs.apply(operation)
        }

        for operation in DocumentMerge.merge(base: base, ours: ours, theirs: theirs).operations {
            try ours.apply(operation)
        }

        #expect(ours.nodes["Kay"] == nil)
    }

    @Test("Redo repeats a detaching delete made beside a dropped fill", arguments: [false, true])
    func redo(collaborative: Bool) throws {
        let session = try DocumentSession(document: parsed(), author: author, collaborative: collaborative)
        _ = try session.submit(.local(LocalEdit(operations: removal(in: session.document))))
        _ = try session.submit(.undo)

        _ = try session.submit(.redo)

        #expect(session.document.nodes["Kay"] == nil)
        #expect(try descendants(of: "Use", in: session.document) == descendants(of: "Use", in: EditableDocument(from: parsed())))
    }

    /// An instance someone adds after the delete was made, as a stored `ref` or as a
    /// fill under Pen's key.
    private static let lateInstances = [
        #"{"id": "Late", "type": "ref", "ref": "Kay"}"#,
        #"{"id": "Late", "type": "ref", "ref": "Outer", "descendants": {"Mid/Hole": {"children": [{"id": "Kit", "type": "ref", "ref": "Kay"}]}}}"#,
    ]

    private func insertion(_ json: String) throws -> EditOperation {
        let node = try JSONDecoder().decode(PenNode.self, from: Data(json.utf8))
        return .insertNode(.init(node: node, pageID: nil))
    }

    @Test("A merged delete still refuses for an instance the document draws", arguments: lateInstances)
    func mergeReplayRefusesDrawnInstance(late: String) throws {
        let base = try EditableDocument(from: parsed())
        let ours = try EditableDocument(from: parsed())
        let theirs = try EditableDocument(from: parsed())
        for operation in try removal(in: theirs) {
            try theirs.apply(operation)
        }
        let operations = DocumentMerge.merge(base: base, ours: ours, theirs: theirs).operations
        try ours.apply(insertion(late))

        #expect {
            for operation in operations {
                try ours.apply(operation)
            }
        } throws: { namesOnlyLate($0) }
        #expect(ours.nodes["Kay"] != nil)
    }

    @Test("Redo still refuses for an instance someone else added since the undo", arguments: lateInstances)
    func redoRefusesDrawnInstance(late: String) throws {
        let session = try DocumentSession(document: parsed(), author: author, collaborative: false)
        _ = try session.submit(.local(LocalEdit(operations: removal(in: session.document))))
        _ = try session.submit(.undo)
        try session.document.apply(insertion(late))

        #expect { try session.submit(.redo) } throws: { namesOnlyLate($0) }
        #expect(session.document.nodes["Kay"] != nil)
        #expect(session.document.nodes["Late"] != nil)
    }

    @Test("A replayed delete's rule survives the activity log's encoding")
    func replayedDeleteRoundTrips() throws {
        let doc = try EditableDocument(from: parsed())
        let inverse = try doc.prepareInverse(of: insertion(Self.lateInstances[0]))

        let decoded = try JSONDecoder().decode([EditOperation].self, from: JSONEncoder().encode(inverse))

        #expect(decoded == [.deleteNode(.init(nodeID: "Late", instances: .refuseDrawn))])
    }

    /// Whether an error refuses for the late instance alone, not the dropped one.
    private func namesOnlyLate(_ error: any Error) -> Bool {
        let refusal = String(describing: error)
        return refusal.contains("Late") && !refusal.contains("Nope")
    }

    private func descendants(of refID: String, in document: EditableDocument) -> [String: PenDescendantOverride] {
        guard case let .ref(data)? = document.nodes[refID]?.kind else { return [:] }
        return data.descendants ?? [:]
    }
}
