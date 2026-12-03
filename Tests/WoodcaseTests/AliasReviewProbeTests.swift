//
//  AliasReviewProbeTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Red probes from the review of commit 7464657 (component-keeping detaches). Each is
/// disabled until its finding is fixed.
struct AliasReviewProbeTests {
    private static let kay = """
    {"id": "Kay", "type": "frame", "reusable": true, "width": 20, "height": 20,
     "children": [{"id": "Dot", "type": "rectangle", "width": 5, "height": 5}]}
    """

    private static let simple = """
    \(kay),
    {"id": "Ali", "type": "ref", "ref": "Kay", "reusable": true},
    {"id": "Use", "type": "ref", "ref": "Ali", "descendants": {"Dot": {"width": 9}}}
    """

    private let ana = Author(name: "ana", peerID: PeerID(rawValue: "peer-ana"))
    private let bo = Author(name: "bo", peerID: PeerID(rawValue: "peer-bo"))

    private func parsed(_ children: String) throws -> PenDocument {
        try PenParser.parse(Data("{\"version\": \"2.21\", \"children\": [\(children)]}".utf8))
    }

    private func keys(_ id: String, in document: EditableDocument) throws -> Set<String> {
        guard case let .ref(data)? = document.nodes[id]?.kind else { throw EditingError.notARefNode(id: id) }
        return Set((data.descendants ?? [:]).keys)
    }

    static let concurrent: [[EditOperation]] = [
        [.detachRef(.init(refNodeID: "Ali")), .detachRef(.init(refNodeID: "Ali"))],
        [
            .deleteNode(.init(nodeID: "Kay", instances: .detach)),
            .deleteNode(.init(nodeID: "Kay", instances: .detach)),
        ],
        [.deleteNode(.init(nodeID: "Kay", instances: .detach)), .detachRef(.init(refNodeID: "Ali"))],
    ]

    @Test("Concurrent detaches leave a kept component one copy", .disabled("Issue 0CMxmi (revalias 1)"), arguments: concurrent)
    func concurrentDetaches(operations: [EditOperation]) throws {
        let doc = try EditableDocument(from: parsed(Self.simple), peerID: ana.peerID)
        let peer = try EditableDocument(from: parsed(Self.simple), peerID: bo.peerID)

        let ours = try doc.applyLocal(operations[0])
        let theirs = try peer.applyLocal(operations[1])
        _ = doc.applyRemote(theirs)
        _ = peer.applyRemote(ours)

        #expect(doc.children["Ali"]?.count == 1)
    }

    /// Pen (CLI 0.3.22, `Delete("Kay")`) re-saves `Ali/Dot` as the copy's bare id.
    @Test("An alias inside a component moves the outer instances' keys", .disabled("Issue NKiVWw (revalias 2)"))
    func aliasInsideComponent() throws {
        let doc = try EditableDocument(from: parsed("""
        \(Self.kay),
        {"id": "Wrap", "type": "frame", "reusable": true, "width": 40, "height": 40,
         "children": [{"id": "Ali", "type": "ref", "ref": "Kay", "reusable": true}]},
        {"id": "Us3", "type": "ref", "ref": "Wrap", "descendants": {"Ali/Dot": {"width": 15}}}
        """))

        try doc.apply(.deleteNode(.init(nodeID: "Kay", instances: .detach)))

        let copy = try #require(doc.children["Ali"]?.first)
        #expect(try keys("Us3", in: doc) == [copy])
    }

    /// Pen draws and keeps `Rr` on an instance of this alias and drops `Dot`; its
    /// `Delete("Kay")` leaves the replacement's id `Rr` and the key as they are.
    @Test("A key naming a node the alias writes in place of another reaches the copy", .disabled("Issue 9TvpXo (revalias 3)"))
    func aliasReplacement() throws {
        let doc = try EditableDocument(from: parsed("""
        \(Self.kay),
        {"id": "Chip", "type": "frame", "reusable": true, "width": 20, "height": 20,
         "children": [{"id": "Own", "type": "rectangle", "width": 4, "height": 4}]},
        {"id": "Ali", "type": "ref", "ref": "Kay", "reusable": true,
         "descendants": {"Dot": {"id": "Rr", "type": "ref", "ref": "Chip"}}},
        {"id": "Use", "type": "ref", "ref": "Ali", "descendants": {"Rr": {"height": 30}}},
        {"id": "Us2", "type": "ref", "ref": "Ali", "descendants": {"Dot": {"height": 31}}}
        """))

        try doc.apply(.detachRef(.init(refNodeID: "Ali")))

        let copy = try #require(doc.children["Ali"]?.first)
        #expect(try keys("Use", in: doc) == [copy])
        #expect(try keys("Us2", in: doc) == ["Dot"])
    }

    @Test("A rekey leaves a key through another ref that shares a fill ref's id", .disabled("Issue jGJSKe (revalias 4)"))
    func fillIDCollision() throws {
        let doc = try EditableDocument(from: parsed("""
        \(Self.kay),
        {"id": "Oth", "type": "frame", "reusable": true, "width": 20, "height": 20,
         "children": [{"id": "Dot", "type": "rectangle", "width": 5, "height": 5}]},
        {"id": "Ali", "type": "ref", "ref": "Kay", "reusable": true},
        {"id": "Box", "type": "frame", "reusable": true, "width": 80, "height": 30, "children": [
          {"id": "Hole", "type": "frame", "slot": [], "width": 80, "height": 30}]},
        {"id": "Us4", "type": "ref", "ref": "Box", "descendants": {"Hole": {"children": [
          {"id": "Wr", "type": "ref", "ref": "Ali"}]}}},
        {"id": "Hld", "type": "frame", "reusable": true, "width": 80, "height": 30, "children": [
          {"id": "Wr", "type": "ref", "ref": "Oth"}]},
        {"id": "Us6", "type": "ref", "ref": "Hld", "descendants": {"Wr/Dot": {"width": 17}}},
        {"id": "Lnk", "type": "connection", "source": {"path": "Us6/Wr/Dot", "anchor": "right"},
         "target": {"path": "Us4", "anchor": "left"}}
        """))

        try doc.apply(.detachRef(.init(refNodeID: "Ali")))

        #expect(try keys("Us6", in: doc) == ["Wr/Dot"])
        guard case let .connection(link)? = doc.nodes["Lnk"]?.kind else {
            Issue.record("The connector is gone")
            return
        }
        #expect(link.source.path == "Us6/Wr/Dot")
    }

    /// Pen (CLI 0.3.22, `Delete("Oth")`) keeps the id `Wr` for the copy in the alias's
    /// fill and moves `Wr/Pip` to the copied node's bare id.
    @Test("A detach inside an alias's fill keeps its instances' overrides", .disabled("Issue MeSr49 (revalias 5)"))
    func detachInsideAliasFill() throws {
        let doc = try EditableDocument(from: parsed("""
        {"id": "Kay", "type": "frame", "reusable": true, "width": 40, "height": 40, "children": [
          {"id": "Hole", "type": "frame", "slot": [], "width": 30, "height": 30}]},
        {"id": "Oth", "type": "frame", "reusable": true, "width": 9, "height": 9, "children": [
          {"id": "Pip", "type": "rectangle", "width": 2, "height": 2}]},
        {"id": "Ali", "type": "ref", "ref": "Kay", "reusable": true, "descendants": {"Hole": {"children": [
          {"id": "Wr", "type": "ref", "ref": "Oth"}]}}},
        {"id": "Use", "type": "ref", "ref": "Ali", "descendants": {"Wr/Pip": {"width": 6}, "Wr": {"height": 20}}}
        """))

        try doc.apply(.deleteNode(.init(nodeID: "Oth", instances: .detach)))

        let expanded = PenRefExpander.expand(doc.materialize())
        let use = try #require(expanded.firstPageChildren.first { $0.id.hasPrefix("Use") })
        let text = try String(decoding: JSONEncoder().encode(use), as: UTF8.self)
        #expect(text.contains("\"height\":20"), "\(text)")
        #expect(text.contains("\"width\":6"), "\(text)")
    }

    @Test("Undoing a detach keeps another author's later root override on a rekeyed instance", .disabled("Issue fCywXL (revalias 6)"))
    func undoKeepsTheirRootOverride() throws {
        let original = try parsed(Self.simple)
        let session = DocumentSession(document: original, author: ana, collaborative: true)
        let peer = SessionTestPeer(bo, document: original)
        let change = try session.submit(.local(LocalEdit(operations: [.detachRef(.init(refNodeID: "Ali"))])))
        peer.receive(change)
        let theirs = EditOperation.overrideRoot(.init(refNodeID: "Use", properties: ["fill": .string("#00ff00")]))
        try session.submit(.remote(peer.edit(theirs), from: bo))

        let undone = try session.submit(.undo)

        guard case let .ref(data)? = session.document.nodes["Use"]?.kind else {
            Issue.record("Use is gone")
            return
        }
        #expect(data.rootOverrides?["fill"] != nil || !undone.kept.isEmpty)
    }
}
