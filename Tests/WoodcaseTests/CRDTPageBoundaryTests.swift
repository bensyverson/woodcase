//
//  CRDTPageBoundaryTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// What the boundary refuses of a peer's page work, and what it takes and settles.
@MainActor
struct CRDTPageBoundaryTests {
    private static let bo = PeerID(rawValue: "bo")

    private static func replica() -> EditableDocument {
        EditableDocument(from: CRDTPagePeers.document(), peerID: PeerID(rawValue: "ana"))
    }

    private static func operation(_ payload: CRDTOperation.Payload) -> CRDTOperation {
        CRDTOperation(id: Timestamp(time: 50, peerID: bo), dependencies: VectorClock(), payload: payload)
    }

    @Test("A page no document could hold is refused at the boundary, logging nothing",
          arguments: ["__root__", "a/b", ""])
    func invalidPageID(id: String) {
        let document = Self.replica()
        let create = Self.operation(.createPage(CRDTOperation.CreatePage(pageID: id, name: nil, extras: PenExtras())))

        #expect(document.applyRemote(create) == .invalidPageID(id))
        #expect(document.pendingOperations(since: VectorClock()).isEmpty)
    }

    @Test("Extras that would overwrite a page's own keys are refused", arguments: ["type", "id", "name", "children"])
    func reservedExtras(key: String) {
        let document = Self.replica()
        let extras = PenExtras([key: .string("x")])
        let write = Self.operation(.setPageProperty(CRDTOperation.SetPageProperty(pageID: "pgA", write: .extras(extras))))
        let create = Self.operation(.createPage(CRDTOperation.CreatePage(pageID: "pgNew", name: nil, extras: extras)))

        #expect(document.applyRemote(write) == .reservedPageExtras(pageID: "pgA", key: key))
        #expect(document.applyRemote(create) == .reservedPageExtras(pageID: "pgNew", key: key))
    }

    @Test("A write to a page nothing created, and a move giving a page a parent, are taken and change nothing shown")
    func stateDependentWorkIsTaken() {
        let document = Self.replica()
        let before = document.materialize()

        #expect(document.applyRemote(Self.operation(
            .setPageProperty(CRDTOperation.SetPageProperty(pageID: "nope1", write: .name("x")))
        )) == nil)
        let move = CRDTOperation(
            id: Timestamp(time: 51, peerID: Self.bo),
            dependencies: VectorClock(),
            payload: .treeMove(CRDTOperation.TreeMove(nodeID: "pgC", newParentID: "fa1"))
        )
        #expect(document.applyRemote(move) == nil)

        #expect(document.materialize() == before)
        document.reconcileChildrenWithParents()
        #expect(document.materialize() == before)
    }

    @Test("Page operations survive the wire")
    func wire() throws {
        let payloads: [CRDTOperation.Payload] = [
            .createPage(CRDTOperation.CreatePage(pageID: "pgN", name: nil, extras: PenExtras(["zz": .int(1)]))),
            .deletePage(CRDTOperation.DeletePage(pageID: "pgN")),
            .setPageProperty(CRDTOperation.SetPageProperty(pageID: "pgN", write: .name(nil))),
        ]
        for payload in payloads {
            let operation = Self.operation(payload)
            let data = try JSONEncoder().encode(operation)
            #expect(try JSONDecoder().decode(CRDTOperation.self, from: data) == operation)
        }
    }

    @Test("A snapshot without page records or kind registers does not decode", arguments: ["pageRecords", "kinds"])
    func snapshotRequiresPages(field: String) throws {
        let snapshot = try #require(Self.replica().stateTransfer()).snapshot
        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(snapshot)) as? [String: Any])
        #expect(object.removeValue(forKey: field) != nil)
        let data = try JSONSerialization.data(withJSONObject: object)

        #expect(throws: DecodingError.self) { try JSONDecoder().decode(CRDTSnapshot.self, from: data) }
    }

    @Test("A transfer holding an id twice, on two pages or as page and node, is refused",
          arguments: ["ra1", "pgA"])
    func repeatedID(id: String) throws {
        var transfer = try #require(Self.replica().stateTransfer())
        transfer.document.pages[2].children.append(CRDTPagePeers.rect(id))

        #expect(throws: RemoteInputError.transferRepeatsID(id)) { try transfer.validate() }
    }

    @Test("A transfer whose pages are not the ones its state shows is refused")
    func pagesDisagree() throws {
        var transfer = try #require(Self.replica().stateTransfer())
        transfer.document.pages.removeLast()

        #expect(throws: RemoteInputError.transferPagesDisagree(document: ["pgA", "pgB"], state: ["pgA", "pgB", "pgC"])) {
            try transfer.validate()
        }
    }

    @Test("A replica whose every page id became a node still shows a page")
    func everyPageIDReused() {
        let document = EditableDocument(
            from: PenDocument(version: "2.26", pages: [PenPage(id: "pgA", name: "A")]), peerID: PeerID(rawValue: "ana")
        )
        document.applyRemote(Self.operation(
            .createNode(CRDTOperation.CreateNode(node: CRDTPagePeers.rect("pgA"), parentID: nil))
        ))

        #expect(document.pages.map(\.id) == ["page"])
        #expect(document.rootIDs(onPage: "page") == ["pgA"])
        document.reconcileChildrenWithParents()
        #expect(document.rootIDs(onPage: "page") == ["pgA"])
    }

    @Test("Replicas seeded under the old scheme do not match this one's")
    func seedScheme() {
        #expect(String(decoding: SeedFingerprint.schemePrefix, as: UTF8.self) == "woodcase.crdt-seed.v2\n")
    }
}
