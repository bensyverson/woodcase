//
//  PageGuardProbeTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Red probes for open findings about component guards and merges across pages, each
/// disabled until its finding is fixed.
@MainActor
struct PageGuardProbeTests {
    private static func file(_ first: [String], _ second: [String] = []) throws -> PenDocument {
        var pages = [#"{"type":"page","id":"pgOne","name":"Home","children":[\#(first.joined(separator: ","))]}"#]
        if !second.isEmpty {
            pages.append(#"{"type":"page","id":"pgTwo","name":"Parts","children":[\#(second.joined(separator: ","))]}"#)
        }
        return try PenParser.parse(Data(#"{"version":"2.26","children":[\#(pages.joined(separator: ","))]}"#.utf8))
    }

    private static func frame(_ id: String, reusable: Bool = false, _ children: [String] = []) -> String {
        let flag = reusable ? #","reusable":true"# : ""
        return #"{"id":"\#(id)","type":"frame","width":50,"height":50\#(flag),"children":[\#(children.joined(separator: ","))]}"#
    }

    private static func ref(_ id: String, _ component: String, _ extra: String = "") -> String {
        #"{"id":"\#(id)","type":"ref","ref":"\#(component)"\#(extra)}"#
    }

    private static let rect = #"{"id":"rect1","type":"rectangle","width":5,"height":5}"#

    private static func session(_ document: PenDocument, collaborative: Bool = false) -> DocumentSession {
        DocumentSession(
            document: document, author: Author(name: "ana", peerID: PeerID(rawValue: "ana")),
            collaborative: collaborative, merger: .threeWay
        )
    }

    private static func ids(_ document: PenDocument) -> [String] {
        var result: [String] = []
        var pending = document.allPageChildren
        while let node = pending.popLast() {
            result.append(node.id)
            pending += node.kind.inlineChildren
        }
        return result
    }

    private static func duplicates(_ document: PenDocument) -> [String] {
        Dictionary(grouping: ids(document), by: \.self).filter { $0.value.count > 1 }.keys.sorted()
    }

    private static func insertInstance(of component: String, into session: DocumentSession) throws {
        let node = PenNode(id: "mine1", common: PenNodeCommon(), kind: .ref(PenNode.RefData(ref: component)))
        try session.submit(.local(LocalEdit(operations: [.insertNode(EditOperation.InsertNode(node: node, parentID: nil))])))
    }

    private static func delete(_ id: String, in session: DocumentSession) throws {
        try session.submit(.local(LocalEdit(operations: [.deleteNode(EditOperation.DeleteNode(nodeID: id))])))
    }

    @Test(
        "A peer that only receives a file merge's operations keeps a component the file moved to page two",
        .disabled("Issue Ew4DTC: a collaborator never gets the file's pages")
    )
    func peerKeepsMovedComponent() throws {
        let before = try Self.file([Self.frame("comp1", reusable: true), Self.ref("inst1", "comp1")])
        let after = try Self.file([Self.ref("inst1", "comp1")], [Self.frame("comp1", reusable: true)])
        let a = Self.session(before, collaborative: true)
        let b = DocumentSession(
            document: before, author: Author(name: "bo", peerID: PeerID(rawValue: "bo")),
            collaborative: true, merger: .threeWay
        )
        let change = try a.commitFile(after, author: nil)
        try b.submit(.remote(change.broadcast, from: a.author))
        #expect(Self.ids(b.document.materialize()).contains("comp1"))
        #expect(a.document.materialize() == b.document.materialize())
    }

    @Test(
        "A replica joined after a board moved to page two holds one copy when the file moves it back",
        .disabled("Issue Ew4DTC: a collaborator never gets the file's pages")
    )
    func joinedReplicaFollowsMoveBack() throws {
        let before = try Self.file([Self.frame("comp1", reusable: true), Self.ref("inst1", "comp1")])
        let away = try Self.file([Self.ref("inst1", "comp1")], [Self.frame("comp1", reusable: true)])
        let a = Self.session(before, collaborative: true)
        _ = try a.commitFile(away, author: nil)
        let transfer = try #require(a.document.stateTransfer())
        let b = try DocumentSession(joining: transfer, author: Author(name: "bo", peerID: PeerID(rawValue: "bo")))
        let back = try a.commitFile(before, author: nil)
        #expect(a.document.materialize() == before)
        try b.submit(.remote(back.broadcast, from: a.author))
        #expect(Self.duplicates(b.document.materialize()) == [])
    }

    @Test(
        "A frame the file moved to page two is not brought back for a component deleted inside it",
        .disabled("Issue hi6yVV: keeping a component copies nodes the file moved to a later page")
    )
    func movedFrameNotResurrected() throws {
        let before = try Self.file([Self.frame("frm01", [Self.frame("comp1", reusable: true), Self.rect])])
        let after = try Self.file([], [Self.frame("frm01", [Self.rect])])
        let session = Self.session(before)
        try Self.insertInstance(of: "comp1", into: session)
        _ = try session.commitFile(after, author: nil)
        #expect(Self.duplicates(session.document.materialize()) == [])
    }

    @Test(
        "A component kept for an instance does not copy a node the file moved out of it to page two",
        .disabled("Issue hi6yVV: keeping a component copies nodes the file moved to a later page")
    )
    func keptComponentWithMovedChild() throws {
        let before = try Self.file([Self.frame("comp1", reusable: true, [Self.frame("sub01", [Self.rect])])])
        let after = try Self.file([], [Self.frame("sub01", [Self.rect])])
        let session = Self.session(before)
        try Self.insertInstance(of: "comp1", into: session)
        _ = try session.commitFile(after, author: nil)
        #expect(Self.duplicates(session.document.materialize()) == [])
    }

    @Test(
        "A component the file moved to page two and made plain is not kept as a second copy",
        .disabled("Issue hi6yVV: keeping a component copies nodes the file moved to a later page")
    )
    func movedAndNoLongerReusable() throws {
        let before = try Self.file([Self.frame("comp1", reusable: true)])
        let after = try Self.file([], [Self.frame("comp1")])
        let session = Self.session(before)
        try Self.insertInstance(of: "comp1", into: session)
        _ = try session.commitFile(after, author: nil)
        #expect(Self.duplicates(session.document.materialize()) == [])
    }

    @Test(
        "A local delete pending when the file moved the board to page two is reported",
        .disabled("Issue lFZA0n: a pending delete of a moved board is dropped without a word")
    )
    func pendingDeleteOfMovedBoard() throws {
        let before = try Self.file([Self.rect, Self.frame("frm01")])
        let after = try Self.file([Self.rect], [Self.frame("frm01")])
        let session = Self.session(before)
        try Self.delete("frm01", in: session)
        let change = try session.commitFile(after, author: nil)
        #expect(!change.conflicts.isEmpty)
    }

    @Test(
        "Moving two components that use each other leaves a fill instance on page one linked",
        .disabled("Issue JHV1aR: the detaching delete of a cycle detaches fill instances of moved components")
    )
    func movedCycleKeepsFillInstance() throws {
        let x = Self.frame("boxX1", [Self.frame("cmpX1", reusable: true), Self.ref("useY1", "cmpY1")])
        let y = Self.frame("boxY1", [Self.frame("cmpY1", reusable: true), Self.ref("useX1", "cmpX1")])
        let holder = Self.frame("hold1", reusable: true, [Self.frame("slot1")])
        let host = Self.ref("host1", "hold1", #","descendants":{"slot1":{"children":[{"id":"fill1","type":"ref","ref":"cmpX1"}]}}"#)
        let before = try Self.file([x, y, holder, host])
        let after = try Self.file([holder, host], [x, y])
        let session = Self.session(before)
        _ = try session.commitFile(after, author: nil)
        #expect(session.document.materialize() == after)
    }

    @Test(
        "Deleting a component that only a later page uses is refused",
        .disabled("Issue GJZI0P: the delete guard counts instances on page one only"),
        arguments: [false, true]
    )
    func laterPageInstanceGuarded(alias: Bool) throws {
        let user = alias ? Self.ref("alia1", "comp1", #","reusable":true"#) : Self.ref("inst1", "comp1")
        let before = try Self.file([Self.frame("comp1", reusable: true)])
        let after = try Self.file([Self.frame("comp1", reusable: true)], [user])
        let session = Self.session(before)
        _ = try session.commitFile(after, author: nil)
        #expect(throws: (any Error).self) {
            try Self.delete("comp1", in: session)
        }
    }

    @Test(
        "A merge reports a component ours deleted that the file now instances",
        .disabled("Issue TCS39c: an external instance of a locally deleted component dangles without a conflict"),
        arguments: [false, true]
    )
    func externalInstanceOfLocallyDeletedComponent(onLaterPage: Bool) throws {
        let component = Self.frame("comp1", reusable: true)
        let instance = Self.ref("inst1", "comp1")
        let before = try Self.file([component, Self.rect])
        let after = try onLaterPage
            ? Self.file([component, Self.rect], [instance])
            : Self.file([component, Self.rect, instance])
        let session = Self.session(before)
        try Self.delete("comp1", in: session)
        let change = try session.commitFile(after, author: nil)
        #expect(!change.conflicts.isEmpty)
    }

    @Test(
        "Undo restores a delete made while a component is on both pages",
        .disabled("Issue lFZA0n: after a pending edit on a moved component, deleting the extra copy cannot be undone")
    )
    func undoInDuplicateState() throws {
        let before = try Self.file([Self.frame("comp1", reusable: true)])
        let after = try Self.file([], [Self.frame("comp1", reusable: true)])
        let session = Self.session(before)
        var common = try #require(session.document.nodes["comp1"]).common
        common.name = "Mine"
        try session.submit(.local(LocalEdit(operations: [.updateCommon(EditOperation.UpdateCommon(nodeID: "comp1", common: common))])))
        _ = try session.commitFile(after, author: nil)
        try Self.delete("comp1", in: session)
        try session.submit(.undo)
        #expect(session.document.nodes["comp1"] != nil)
    }

    @Test(
        "Undo of a local insert still runs after the file deleted a board before it",
        .disabled("Issue IsHlG3: a file merge claims the placement of a pending insert, so undo keeps it")
    )
    func undoInsertAfterFileDeletedBoard() throws {
        let rest = [Self.frame("comp1", reusable: true), Self.ref("inst1", "comp1")]
        let before = try Self.file([Self.frame("frm01")] + rest)
        let after = try Self.file(rest)
        let session = Self.session(before)
        try Self.delete("inst1", in: session)
        try Self.insertInstance(of: "comp1", into: session)
        _ = try session.commitFile(after, author: nil)
        try session.submit(.undo)
        #expect(session.document.nodes["mine1"] == nil)
    }
}
