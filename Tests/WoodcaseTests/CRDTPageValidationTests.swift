//
//  CRDTPageValidationTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// What a replica refuses of its own page work, of a donor's page records, and the
/// child lists a collaborative replace writes.
@MainActor
struct CRDTPageValidationTests {
    private static func extras(_ key: String) -> PenExtras {
        PenExtras([key: .int(1)])
    }

    @Test("A page insert or update whose extras hold a page's own key is refused, logging nothing",
          arguments: ["children", "id", "name", "type"])
    func reservedExtras(key: String) {
        let peers = CRDTPagePeers()
        let operations: [EditOperation] = [
            .insertPage(EditOperation.InsertPage(page: PenPage(id: "pgN", name: "N", extras: Self.extras(key)))),
            .updatePage(EditOperation.UpdatePage(pageID: "pgB", name: "B", extras: Self.extras(key))),
        ]
        for operation in operations {
            let pageID = if case .insertPage = operation {
                "pgN"
            } else {
                "pgB"
            }
            #expect(throws: EditingError.reservedPageExtras(pageID: pageID, key: key)) {
                try peers[0].applyLocal(operation)
            }
            #expect(throws: EditingError.reservedPageExtras(pageID: pageID, key: key)) {
                try EditableDocument(from: CRDTPagePeers.document()).apply(operation)
            }
        }
        #expect(peers[0].pendingOperations(since: VectorClock()).isEmpty)
    }

    @Test("A direct insert of a page a collaborative document already shows is refused")
    func insertExisting() {
        let peers = CRDTPagePeers()
        let before = peers[0].materialize()

        #expect(throws: EditingError.duplicateNodeID(id: "pgB")) {
            try peers[0].apply(.insertPage(EditOperation.InsertPage(page: PenPage(id: "pgB", name: "again"))))
        }
        #expect(peers[0].materialize() == before)
    }

    @Test("A collaborative replace writes the declaration a plain replace writes", arguments: [true, false])
    func replaceDeclaration(declared: Bool) throws {
        let start = declared ? CRDTPagePeers.rect("one01") : CRDTPagePeers.frame("one01", [])
        let replacement = declared
            ? CRDTPagePeers.frame("one01", [])
            : PenNode(id: "one01", common: PenNodeCommon(name: "one01"), kind: .frame(PenNode.FrameData()))
        let document = PenDocument(version: "2.26", children: [start])
        let operation = EditOperation.replaceSubtree(EditOperation.ReplaceSubtree(node: replacement))
        let alone = EditableDocument(from: document)
        try alone.apply(operation)
        let peers = CRDTPagePeers(document: document)

        try peers.edit(0, operation)
        try peers.sync()

        #expect(peers[0].materialize() == alone.materialize())
        #expect(peers[1].materialize() == alone.materialize())
    }

    @Test("A transfer whose document writes a page's header otherwise than its state is refused",
          arguments: ["name", "extras"])
    func headerDisagrees(field: String) throws {
        var transfer = try #require(CRDTPagePeers()[0].stateTransfer())
        if field == "name" {
            transfer.document.pages[1].name = "Other"
        } else {
            transfer.document.pages[1].extras = PenExtras(["zz": .int(1)])
        }

        #expect(throws: RemoteInputError.transferPageHeaderDisagrees(pageID: "pgB")) { try transfer.validate() }
    }

    @Test("A state transfer with a page record for the page list's id is refused")
    func reservedRecord() throws {
        var transfer = try #require(CRDTPagePeers()[0].stateTransfer())
        transfer.snapshot.pageRecords["__root__"] = CRDTDocument.PageRecord(
            name: "x", extras: PenExtras(), at: Timestamp(time: 1, peerID: PeerID(rawValue: "x"))
        )

        #expect(throws: RemoteInputError.invalidPageID("__root__")) { try transfer.validate() }
    }

    @Test("An honest donor's transfer joins whatever its pages' headers went through, over the wire")
    func honestDonor() throws {
        var seed = CRDTPagePeers.document()
        seed.pages[0].name = nil
        seed.pages[1].extras = PenExtras(["zz": .dictionary(["n": .null, "d": .double(1), "l": .array([.double(1.5)])])])
        let peers = CRDTPagePeers(document: seed)
        try peers.edit(0, .updatePage(EditOperation.UpdatePage(pageID: "pgC", name: nil, extras: PenExtras(["q": .double(2)]))))
        try peers.edit(1, .updatePage(EditOperation.UpdatePage(pageID: "pgC", name: "bo's", extras: PenExtras())))
        try peers.edit(1, .deletePage(EditOperation.DeletePage(pageID: "pgA")))
        try peers.edit(1, .deletePage(EditOperation.DeletePage(pageID: "pgB")))
        try peers.edit(0, .deletePage(EditOperation.DeletePage(pageID: "pgC")))
        try peers.sync()

        for index in 0 ..< 2 {
            let sent = try #require(peers[index].stateTransfer())
            let received = try JSONDecoder().decode(CRDTStateTransfer.self, from: JSONEncoder().encode(sent))
            let joined = try EditableDocument(joining: received, peerID: PeerID(rawValue: "join"))
            // The wire reads a whole double back as an integer: the same bytes.
            #expect(try PenParser.encodeCanonical(joined.materialize())
                == PenParser.encodeCanonical(peers[index].materialize()))
        }
    }
}
