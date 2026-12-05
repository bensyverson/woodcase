//
//  ComponentDeleteFillConnectorTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A delete that detaches an instance written inside a slot fill rewrites the connector
/// ends naming it, or a node drawn inside it, to the detached copy — as a stored detach
/// does — in the flat store, the collaborative decomposition, the batch and the inverse.
@MainActor
struct ComponentDeleteFillConnectorTests {
    // MARK: - Fixture

    /// `Card1` fills `Card`'s `Body` with `Btn2`, a `Btn` instance, and `Tag`, a `Badge`
    /// instance filling its own `Hole` with `Btn3`. The connectors end on `Btn2`
    /// (`KRoot`), on its label (`KLbl`), on `Btn3`'s label through `Tag` (`KNest`), and on
    /// nothing a delete touches (`KOther`).
    private static let json = #"""
    {"version": "2.17", "children": [
      {"id": "Btn", "type": "frame", "name": "Btn", "reusable": true, "width": 40, "height": 20, "children": [
        {"id": "Label", "type": "text", "name": "Label", "content": "go"}]},
      {"id": "Card", "type": "frame", "name": "Card", "reusable": true, "width": 200, "height": 100, "children": [
        {"id": "Body", "name": "Body", "type": "frame", "slot": ["frame", "ref"], "width": 150, "height": 80}]},
      {"id": "Badge", "type": "frame", "name": "Badge", "reusable": true, "width": 60, "height": 20, "children": [
        {"id": "Hole", "name": "Hole", "type": "frame", "slot": ["ref"], "width": 40, "height": 12}]},
      {"id": "Card1", "type": "ref", "name": "Card1", "ref": "Card", "descendants": {
        "Body": {"children": [
          {"id": "Btn2", "type": "ref", "name": "Btn2", "ref": "Btn"},
          {"id": "Tag", "type": "ref", "name": "Tag", "ref": "Badge", "descendants": {
            "Hole": {"children": [{"id": "Btn3", "type": "ref", "name": "Btn3", "ref": "Btn"}]}}}]}}},
      {"id": "Loose", "type": "rectangle", "name": "Loose", "width": 10, "height": 10},
      {"id": "KRoot", "type": "connection", "source": {"path": "Card1/Btn2", "anchor": "right"},
        "target": {"path": "Loose", "anchor": "left"}},
      {"id": "KLbl", "type": "connection", "source": {"path": "Card1/Btn2/Label", "anchor": "right"},
        "target": {"path": "Loose", "anchor": "left"}},
      {"id": "KNest", "type": "connection", "source": {"path": "Card1/Tag/Btn3/Label", "anchor": "right"},
        "target": {"path": "Card1/Btn2/Label", "anchor": "left"}},
      {"id": "KOther", "type": "connection", "source": {"path": "Card1/Tag", "anchor": "right"},
        "target": {"path": "Loose", "anchor": "left"}}
    ]}
    """#

    private func editable(peerID: PeerID? = nil) throws -> EditableDocument {
        let parsed = try PenParser.parse(Data(Self.json.utf8))
        if let peerID {
            return EditableDocument(from: parsed, peerID: peerID)
        }
        return EditableDocument(from: parsed)
    }

    private let deleteBtn = EditOperation.deleteNode(EditOperation.DeleteNode(nodeID: "Btn", instances: .detach))

    // MARK: - Helpers

    /// A connector's two end paths, source first.
    private func ends(_ id: String, in doc: EditableDocument) -> [String]? {
        ConnectorFixture.ends(of: doc.nodes[id])
    }

    /// One node JSON's id.
    private func id(of value: AnyCodable?) -> String? {
        guard case let .dictionary(node)? = value, case let .string(id)? = node["id"] else { return nil }
        return id
    }

    /// The children a node JSON holds.
    private func children(of value: AnyCodable?) -> [AnyCodable] {
        guard case let .dictionary(node)? = value, case let .array(children)? = node["children"] else { return [] }
        return children
    }

    /// The fill a ref JSON or stored ref writes for one key.
    private func fill(_ key: String, of descendants: [String: PenDescendantOverride]?) -> [AnyCodable] {
        guard case let .array(children)? = descendants?[key]?.properties["children"] else { return [] }
        return children
    }

    /// The ids the detached copies took: `Btn2`'s root and label, and `Btn3`'s label.
    private func detachedIDs(in doc: EditableDocument) -> (root: String, label: String, nested: String)? {
        guard case let .ref(card)? = doc.nodes["Card1"]?.kind else { return nil }
        let body = fill("Body", of: card.descendants)
        guard let root = id(of: body.first),
              let label = id(of: children(of: body.first).first),
              case let .dictionary(tag)? = body.last,
              case let .dictionary(map)? = tag["descendants"],
              case let .dictionary(hole)? = map["Hole"],
              case let .array(holeFill)? = hole["children"],
              let nested = id(of: children(of: holeFill.first).first)
        else { return nil }
        return (root, label, nested)
    }

    /// The ends every connector should have once the delete has run.
    private func expectRewritten(in doc: EditableDocument, sourceLocation: SourceLocation = #_sourceLocation) throws {
        let ids = try #require(detachedIDs(in: doc), "the fill instances are detached", sourceLocation: sourceLocation)
        #expect(ends("KRoot", in: doc) == ["Card1/\(ids.root)", "Loose"], sourceLocation: sourceLocation)
        #expect(ends("KLbl", in: doc) == ["Card1/\(ids.label)", "Loose"], sourceLocation: sourceLocation)
        #expect(
            ends("KNest", in: doc) == ["Card1/Tag/\(ids.nested)", "Card1/\(ids.label)"],
            sourceLocation: sourceLocation
        )
        #expect(ends("KOther", in: doc) == ["Card1/Tag", "Loose"], sourceLocation: sourceLocation)
    }

    // MARK: - Tests

    @Test("A detaching delete rewrites the connector ends into a fill instance to its detached copy")
    func deleteRewritesEnds() throws {
        let doc = try editable()

        try doc.apply(deleteBtn)

        try expectRewritten(in: doc)
    }

    @Test("Every connector end names a node the expanded document draws once the delete has run")
    func rewrittenEndsResolve() throws {
        let doc = try editable()
        try doc.apply(deleteBtn)

        var drawn: Set<String> = []
        var pending = doc.expandedDocument().0.pages[0].children
        while let node = pending.popLast() {
            drawn.insert(node.id)
            pending.append(contentsOf: node.kind.inlineChildren)
        }
        for connector in ["KRoot", "KLbl", "KNest"] {
            let ends = try #require(ends(connector, in: doc))
            for end in ends {
                #expect(drawn.contains(end), "\(connector) ends on \(end)")
            }
        }
    }

    @Test("The inverse of a detaching delete puts the connector ends back")
    func inverseRestoresEnds() throws {
        let doc = try editable()
        let before = doc.materialize()
        let inverse = try doc.prepareInverse(of: deleteBtn)

        try doc.apply(deleteBtn)
        try expectRewritten(in: doc)
        for step in inverse {
            try doc.apply(step)
        }

        #expect(ends("KLbl", in: doc) == ["Card1/Btn2/Label", "Loose"])
        #expect(doc.materialize() == before)
    }

    @Test("A collaborative detaching delete rewrites the ends on both peers, and its undo restores them")
    func collaborativeDeleteRewritesEnds() throws {
        let peerA = try editable(peerID: PeerID(rawValue: "peerA"))
        let peerB = try editable(peerID: PeerID(rawValue: "peerB"))
        let before = peerA.materialize()
        let inverse = try peerA.prepareInverse(of: deleteBtn)

        let ops = try peerA.applyLocal(deleteBtn)
        peerB.applyRemote(ops)

        try expectRewritten(in: peerA)
        #expect(peerB.materialize() == peerA.materialize())

        var undo: [CRDTOperation] = []
        for step in inverse {
            try undo.append(contentsOf: peerA.applyLocal(step))
        }
        peerB.applyRemote(undo)
        #expect(peerA.materialize() == before)
        #expect(peerB.materialize() == before)
    }

    @Test("A detaching delete's change keys name the connectors it rewrites")
    func changeKeysNameRewrittenConnectors() throws {
        let doc = try editable()
        let keys = try Set(ChangeKey.keys(of: deleteBtn, in: doc))
        let touched = Set(keys.compactMap { key -> String? in
            if case let .property(node, _) = key {
                node
            } else {
                nil
            }
        })

        #expect(touched.isSuperset(of: ["KRoot", "KLbl", "KNest"]))
        #expect(!touched.contains("KOther"))
    }

    @Test("A batch rm --detach keeps the connectors into a fill instance, rewritten")
    func batchRemoveKeepsConnectors() throws {
        let doc = try editable()

        let report = try BatchApplier.apply(
            BatchOperation.decodeJSONL(#"{"op":"rm","target":"Btn","detach":true}"#), to: doc
        )

        #expect(report.lines.map(\.status) == [.applied])
        try expectRewritten(in: doc)
    }
}
