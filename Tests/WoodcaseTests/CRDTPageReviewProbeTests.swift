//
//  CRDTPageReviewProbeTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Red probes for findings of the review of collaborative pages, each disabled until
/// its fix lands.
@MainActor
struct CRDTPageReviewProbeTests {
    private static func delete(_ page: String) -> EditOperation {
        .deletePage(EditOperation.DeletePage(pageID: page))
    }

    /// A session showing a kept page, in sync with a file that holds exactly it.
    private static func keptSession() throws -> (DocumentSession, PenDocument) {
        let start = PenDocument(version: "2.26", pages: [
            PenPage(id: "pgA", name: "A", children: []),
            PenPage(id: "pgB", name: "B", children: [CRDTPagePeers.rect("rb1")]),
        ])
        let sessions = ["ana", "bo"].map {
            DocumentSession(
                document: start, author: Author(name: $0, peerID: PeerID(rawValue: $0)), file: nil,
                collaborative: true, merger: .threeWay
            )
        }
        let first = try sessions[0].submit(.local(LocalEdit(operations: [delete("pgA")])))
        let second = try sessions[1].submit(.local(LocalEdit(operations: [delete("pgB")])))
        _ = try sessions[0].submit(.remote(second.broadcast, from: sessions[1].author))
        _ = try sessions[1].submit(.remote(first.broadcast, from: sessions[0].author))
        let file = sessions[0].document.materialize()
        let session = DocumentSession(
            editing: sessions[0].document, author: sessions[0].author, file: nil, synced: file, merger: .threeWay
        )
        return (session, file)
    }

    @Test("A session showing a kept page follows a file that adds or replaces a page",
          .disabled("oFyhlV: a kept page drops mid-merge"), arguments: ["add", "replace", "addAndBoard"])
    func keptPageFollowsFile(shape: String) throws {
        let (session, file) = try Self.keptSession()
        var after = file
        let new = PenPage(id: "pgNew", name: "New", children: [CRDTPagePeers.rect("new1")])
        switch shape {
        case "add": after.pages.append(new)
        case "replace": after.pages = [new]
        default:
            after.pages[0].children.append(CRDTPagePeers.rect("onKept"))
            after.pages.append(new)
        }

        let change = try session.commitFile(after, author: nil)

        if session.document.materialize() != after {
            #expect(session.hasUnsyncedChanges || !change.conflicts.isEmpty)
        }
    }

    @Test("A page header a replica accepts locally is one its peers accept",
          .disabled("5RICYD: reserved page extras are refused only remotely"),
          arguments: ["children", "id", "name", "type"])
    func reservedExtras(key: String) throws {
        let peers = CRDTPagePeers()
        let update = EditOperation.updatePage(EditOperation.UpdatePage(pageID: "pgB", name: "B", extras: PenExtras([key: .int(1)])))
        // Refusing it locally is a fix too.
        guard let change = try? peers.edit(0, update) else { return }
        let received = try peers.sessions[1].submit(.remote(change.broadcast, from: peers.sessions[0].author))
        #expect(received.rejected.isEmpty)
    }

    @Test("A page id a file may hold is one peers accept operations on",
          .disabled("JErUVe: a file's page id with a slash is refused by every peer"))
    func fileHeldPageID() throws {
        let document = try PenParser.parse(Data(#"""
        {"version":"2.26","children":[{"type":"page","id":"a/b","name":"S","children":[]},
        {"type":"page","id":"pgZ","name":"Z","children":[]}]}
        """#.utf8))
        let peers = CRDTPagePeers(document: document)
        let id = try #require(peers.pages(0).first)
        guard let change = try? peers.edit(0, .updatePage(EditOperation.UpdatePage(pageID: id, name: "R", extras: PenExtras())))
        else { return }
        let received = try peers.sessions[1].submit(.remote(change.broadcast, from: peers.sessions[0].author))
        #expect(received.rejected.isEmpty)
    }

    @Test("A collaborative retype by replace keeps the empty child list it writes",
          .disabled("BH9puL: older than pages"))
    func replaceKeepsEmptyList() throws {
        let document = PenDocument(version: "2.26", children: [CRDTPagePeers.rect("one01")])
        let operation = EditOperation.replaceSubtree(EditOperation.ReplaceSubtree(node: CRDTPagePeers.frame("one01", [])))
        let alone = EditableDocument(from: document)
        try alone.apply(operation)
        let shared = EditableDocument(from: document, peerID: PeerID(rawValue: "ana"))

        _ = try shared.applyLocal(operation)

        #expect(shared.materialize() == alone.materialize())
    }

    @Test("A state transfer with reserved keys in a page record is refused",
          .disabled("NaXGQn: snapshot page records are not validated"))
    func hostilePageRecord() throws {
        let peers = CRDTPagePeers()
        var transfer = try #require(peers[0].stateTransfer())
        transfer.snapshot.pageRecords["pgB"] = CRDTDocument.PageRecord(
            name: "B", extras: PenExtras(["children": .int(1)]), at: Timestamp(time: 1, peerID: PeerID(rawValue: "x"))
        )

        #expect(throws: RemoteInputError.self) {
            _ = try EditableDocument(joining: transfer, peerID: PeerID(rawValue: "join"))
        }
    }
}
