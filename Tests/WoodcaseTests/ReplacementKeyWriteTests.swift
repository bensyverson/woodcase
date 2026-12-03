//
//  ReplacementKeyWriteTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A node a component writes in place of another is addressed by the replaced node's id
/// and keyed by its own, and so is everything drawn inside it.
///
/// The verdicts are `slot-override-replacements.pen`'s
/// (`project/2026-12-02-slot-override-keys-0.3.22.md`).
@MainActor
struct ReplacementKeyWriteTests {
    private func document(use component: String, descendants: String = "{}") throws -> EditableDocument {
        var document = try SlotOverrideKeyCases.document("slot-override-replacements.pen")
        let json = """
        {"version": "2.21", "children": [
          {"id": "Use", "name": "Use", "type": "ref", "ref": "\(component)", "descendants": \(descendants)}
        ]}
        """
        document.firstPageChildren += try PenParser.parse(Data(json.utf8)).firstPageChildren
        return EditableDocument(from: document)
    }

    private func override(_ address: String, _ props: [String: AnyCodable], in doc: EditableDocument) throws {
        _ = try BatchApplier.applyOne(.override(BatchOperation.OverrideOp(
            target: #require(NodeAddress(address)), props: props
        )), to: doc)
    }

    private func stored(in doc: EditableDocument) -> [String: PenDescendantOverride] {
        guard case let .ref(data) = doc.nodes["Use"]?.kind else { return [:] }
        return data.descendants ?? [:]
    }

    private func fill(of id: String, in doc: EditableDocument) throws -> AnyCodable? {
        var pending = try [doc.expandRef(nodeID: "Use").expandedNode]
        while let next = pending.popLast() {
            // A replaced node that is an instance is drawn as its component's root.
            if next.id == id || next.id == "\(id)/Eee" {
                guard case let .dictionary(object) = try NodePropertyCodec.encode(next) else { return nil }
                return object["fill"]
            }
            pending.append(contentsOf: next.kind.inlineChildren)
        }
        return nil
    }

    nonisolated static let spellings: [(String, String, String)] = [
        ("Rep2", "Use/Mm/Xx", "Xe"),
        ("Rep2", "Use/Mm/Xx/Ee1", "Xe/Ee1"),
        ("Rep", "Use/Nn/Xx", "Xr"),
        ("Rep", "Use/Nn/Yy", "Yy"),
        ("Rep9", "Use/Pp/Mm/Xx", "Pp/Mm/Xe"),
        ("Rep9", "Use/Pp/Mm/Xx/Ee1", "Pp/Mm/Xe/Ee1"),
        ("Rep5", "Use/M5/Rr/Ee1", "Rr/Ee1"),
        ("Rq7", "Use/Q7/Mm/Xx", "Zr"),
        ("Rq8", "Use/Q8/Nn/Xx", "Q8/Nn/Xr"),
        ("Rq8", "Use/Q8/Nn/Wy", "Wy"),
        ("Scr09", "Use/Out9/Ins0A/InsB/Wr9", "Wr9"),
        ("ScrC", "Use/OutB/Ins0C/Wq", "Wq"),
        ("ScrF", "Use/OutE/OutD/Ins0C/Vv", "Vv"),
    ]

    @Test("A write by address stores the key Pen keeps, and it draws", arguments: spellings)
    func storesPensKey(component: String, address: String, key: String) throws {
        let doc = try document(use: component)

        try override(address, ["fill": .string("#0000FF")], in: doc)

        #expect(stored(in: doc).keys.sorted() == [key])
        // The expansion prefixes ids with every instance on the way down.
        #expect(try fill(of: address, in: doc) == .string("#0000FF"))
    }

    @Test("Writing a stored node again reuses its entry", arguments: spellings)
    func secondWriteMerges(component: String, address: String, key: String) throws {
        let doc = try document(use: component)

        try override(address, ["fill": .string("#0000FF")], in: doc)
        try override(address, ["opacity": .double(0.5)], in: doc)

        #expect(stored(in: doc).keys.sorted() == [key])
        #expect(stored(in: doc)[key]?.properties.keys.sorted() == ["fill", "opacity"])
    }

    @Test("A raw operation takes the replacement's key and refuses the replaced id's")
    func rawOperations() throws {
        let doc = try document(use: "Rep2")

        #expect(throws: EditingError.self) {
            try doc.apply(.overrideDescendant(.init(
                refNodeID: "Use", descendantID: "Mm/Xx/Ee1", properties: ["opacity": .double(0.5)]
            )))
        }
        try doc.apply(.overrideDescendant(.init(
            refNodeID: "Use", descendantID: "Xe/Ee1", properties: ["opacity": .double(0.5)]
        )))
    }

    @Test("Lint names the replacement's key for the replaced id's")
    func lintNamesTheReplacementKey() throws {
        let doc = try document(use: "Rep2", descendants: ##"{"Mm/Xx/Ee1": {"fill": "#0000FF"}}"##)

        let finding = try #require(DocumentLinter.findings(in: doc).first {
            $0.check == .overrideTargetNotFound && $0.nodeID == "Use"
        })

        #expect(finding.message.contains("keeps that node only under `Xe/Ee1`"), "\(finding.message)")
    }

    @Test("An expanded tree shows what a component filled by Pen's key, not the default it replaced")
    func expandedTreeShowsOuterFills() throws {
        let doc = try document(use: "Scr09")

        let ids = try TreeView.rows(of: doc, root: "Use", expandInstances: true).map(\.id)

        #expect(ids.contains("Use/Out9/Ins0A/InsB/Wr9"), "\(ids)")
        #expect(!ids.contains("Use/Out9/Ins0A/InsB/Inj3"), "\(ids)")
    }

    @Test("An expanded tree shows a fill of a frame injected deeper")
    func expandedTreeShowsDeeperFills() throws {
        let doc = try document(use: "ScrF")

        let ids = try TreeView.rows(of: doc, root: "Use", expandInstances: true).map(\.id)

        #expect(ids.contains("Use/OutE/OutD/Ins0C/Vv"), "\(ids)")
    }
}
