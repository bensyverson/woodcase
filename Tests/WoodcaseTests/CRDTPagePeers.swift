//
//  CRDTPagePeers.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Two or three collaborative sessions over one three-page document, with delivery under
/// the test's control: what each broadcasts waits until the test delivers it.
@MainActor
final class CRDTPagePeers {
    /// Pages `pgA` (a rectangle `ra1`, a frame `fa1` holding `ra2`), `pgB` (rectangles
    /// `rb1` and `rb2`, a frame `fb1`) and `pgC` (a rectangle `rc1`).
    static func document() -> PenDocument {
        PenDocument(version: "2.26", pages: [
            PenPage(id: "pgA", name: "A", children: [rect("ra1"), frame("fa1", [rect("ra2")])]),
            PenPage(id: "pgB", name: "B", children: [rect("rb1"), rect("rb2"), frame("fb1", [])]),
            PenPage(id: "pgC", name: "C", children: [rect("rc1")]),
        ])
    }

    static func rect(_ id: String) -> PenNode {
        PenNode(id: id, common: PenNodeCommon(name: id), kind: .rectangle(PenNode.RectangleData(width: .fixed(10))))
    }

    static func frame(_ id: String, _ children: [PenNode]) -> PenNode {
        PenNode(id: id, common: PenNodeCommon(name: id), kind: .frame(PenNode.FrameData(children: children)))
    }

    private let seed: PenDocument

    /// The sessions, one per peer.
    let sessions: [DocumentSession]

    private var inFlight: [[(operations: [CRDTOperation], from: Author)]]

    /// Every operation broadcast, in the order the edits were made.
    private(set) var log: [CRDTOperation] = []

    init(_ count: Int = 2, document: PenDocument = CRDTPagePeers.document()) {
        seed = document
        sessions = (0 ..< count).map { index in
            let name = ["ana", "bo", "cy"][index]
            return DocumentSession(
                document: document, author: Author(name: name, peerID: PeerID(rawValue: name)),
                file: nil, collaborative: true
            )
        }
        inFlight = Array(repeating: [], count: count)
    }

    subscript(_ index: Int) -> EditableDocument {
        sessions[index].document
    }

    /// Submits an origin on one peer and queues what it broadcasts for the others.
    @discardableResult
    func submit(_ origin: SessionOrigin, on index: Int) throws -> CommittedChange {
        let change = try sessions[index].submit(origin)
        log += change.broadcast
        for other in sessions.indices where other != index {
            inFlight[other].append((change.broadcast, sessions[index].author))
        }
        return change
    }

    /// Edits one peer.
    @discardableResult
    func edit(_ index: Int, _ operations: EditOperation...) throws -> CommittedChange {
        try submit(.local(LocalEdit(operations: operations)), on: index)
    }

    /// Delivers everything in flight, to every peer.
    func sync() throws {
        for index in sessions.indices {
            let waiting = inFlight[index]
            inFlight[index] = []
            for batch in waiting {
                let change = try sessions[index].submit(.remote(batch.operations, from: batch.from))
                #expect(change.rejected.isEmpty)
            }
        }
    }

    /// The canonical bytes of one peer's document.
    func bytes(_ index: Int) throws -> String {
        try String(decoding: PenParser.encodeCanonical(self[index].materialize()), as: UTF8.self)
    }

    /// Expects every peer to hold the same bytes, a whole-document reconciliation to
    /// change none of them, and a replica replaying the whole log from the seed to agree.
    func expectConverged(sourceLocation: SourceLocation = #_sourceLocation) throws {
        let first = try bytes(0)
        for index in sessions.indices {
            #expect(try bytes(index) == first, sourceLocation: sourceLocation)
            self[index].reconcileChildrenWithParents()
            #expect(try bytes(index) == first, "whole reconcile differs", sourceLocation: sourceLocation)
        }
        let replay = EditableDocument(from: seed, peerID: PeerID(rawValue: "replay"))
        replay.applyRemote(log.reversed())
        let replayed = try String(decoding: PenParser.encodeCanonical(replay.materialize()), as: UTF8.self)
        #expect(replayed == first, "replay differs", sourceLocation: sourceLocation)
    }

    /// The ids of a peer's pages, in order.
    func pages(_ index: Int) -> [String] {
        self[index].pages.map(\.id)
    }

    /// The ids of the boards on a page of a peer's document.
    func boards(_ page: String, on index: Int = 0) -> [String] {
        self[index].rootIDs(onPage: page)
    }
}
