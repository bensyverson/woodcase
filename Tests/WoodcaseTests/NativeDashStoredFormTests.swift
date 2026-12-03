//
//  NativeDashStoredFormTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A document holds a dash in the one form that reading its own file gives back, whether
/// the dash arrived by parsing or by an edit: a `null` metadata dash is no key on a node
/// and in the nodes a `ref` writes, and the empty, solid list on a `ref` and in an override,
/// where it clears the component's; a `strokeDash` among a ref's root overrides is the
/// ref's own metadata.
@MainActor
struct NativeDashStoredFormTests {
    private static let component = ##"""
    {"type":"frame","id":"Cmp01","name":"Card","reusable":true,"width":100,"height":100,"stroke":"#000000","strokeWidth":2,"strokeDash":[8,4],
     "children":[{"type":"rectangle","id":"Rec01","name":"Box","width":50,"height":50}]}
    """##

    private static let clear = #""metadata":{"type":"woodcase","woodcase":{"strokeDash":null}}"#

    private static let nullMetadata = AnyCodable.dictionary([
        "type": .string("woodcase"), "woodcase": .dictionary(["strokeDash": .null]),
    ])

    private static func file(_ nodes: String...) -> Data {
        Data(#"{"version":"2.26","children":[{"type":"page","id":"page","name":"Page 1","children":[\#(nodes.joined(separator: ","))]}]}"#.utf8)
    }

    private static func node(shape: String) -> String {
        switch shape {
        case "override": #"{"type":"ref","id":"Ref01","ref":"Cmp01","descendants":{"Rec01":{\#(clear)}}}"#
        case "ref": #"{"type":"ref","id":"Ref01","ref":"Cmp01",\#(clear)}"#
        case "node": #"{"type":"rectangle","id":"Ref01",\#(clear)}"#
        case "slotRef": #"{"type":"ref","id":"Ref01","ref":"Cmp01","children":[{"type":"ref","id":"Fil01","ref":"Cmp01",\#(clear)}]}"#
        default: #"{"type":"ref","id":"Ref01","ref":"Cmp01","children":[{"type":"rectangle","id":"Fil01",\#(clear)}]}"#
        }
    }

    private static func document(_ nodes: String...) throws -> EditableDocument {
        try EditableDocument(from: PenParser.parse(file(component, nodes.joined(separator: ","))))
    }

    private static func reread(_ document: EditableDocument) throws -> EditableDocument {
        try EditableDocument(from: PenParser.parse(PenParser.encodeForFile(document.materialize())))
    }

    private static func plainRef(_ extra: String = "") throws -> EditableDocument {
        try document(#"{"type":"ref","id":"Ref01","ref":"Cmp01"\#(extra)}"#)
    }

    // MARK: - Reading

    @Test("A parsed null metadata dash is held as its file is read back", arguments: [
        "override", "ref", "node", "slot", "slotRef",
    ])
    func parsedNull(shape: String) throws {
        let document = try Self.document(Self.node(shape: shape))
        let reread = try Self.reread(document)
        #expect(reread.node(id: "Ref01") == document.node(id: "Ref01"))
        #expect(reread.documentRevision == document.documentRevision)
    }

    @Test("A ref's null metadata dash still clears its component's dash")
    func refNullClears() throws {
        let document = try Self.document(Self.node(shape: "ref"))
        #expect(document.node(id: "Ref01")?.common.metadata?[woodcase: .strokeDash] == .array([]))
        let expanded = PenRefExpander.expand(document.materialize())
        #expect(expanded.firstPageChildren.last?.strokeDash == nil)
    }

    @Test("A write that upgrades a file with a null metadata dash can be undone", arguments: [
        "override", "ref", "node", "slot",
    ])
    func upgradeThenUndo(shape: String) async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("NativeDashStoredForm-\(UUID().uuidString)")
            .resolvingSymlinksInPath()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let log = ActivityLog(home: directory.appendingPathComponent("home"))
        let url = directory.appendingPathComponent("design.pen")
        try Self.file(Self.component, Self.node(shape: shape), #"{"type":"rectangle","id":"Oth01","name":"Other"}"#)
            .write(to: url)

        var reported = ""
        try await PenFileTransaction.run(at: url, identity: "ana", log: log) { document, recorder in
            try recorder.apply(.setProperties(.init(nodeID: "Oth01", properties: ["common.name": .string("Renamed")])))
            reported = document.documentRevision
        }
        let reread = try EditableDocument(from: PenParser.parse(Data(contentsOf: url)))
        #expect(reread.documentRevision == reported)
        let result = try await PenFileTransaction.run(at: url, identity: "ana", log: log) { document, recorder in
            try ActivityUndo.reverse(in: document, through: recorder, editing: url, log: log, identity: "ana")
        }.value
        #expect(result.undone.count == 1, "\(String(describing: result.stopped))")
    }

    // MARK: - Writing

    @Test("A write of whole metadata holding a null dash leaves the document its file reads as", arguments: [
        "override", "ref", "node",
    ])
    func metadataNullWrite(shape: String) throws {
        let document = try Self.plainRef()
        let target = shape == "node" ? "Rec01" : "Ref01"
        let operation: EditOperation = shape == "override"
            ? .overrideDescendant(.init(refNodeID: "Ref01", descendantID: "Rec01", properties: ["metadata": Self.nullMetadata], unset: []))
            : .setProperties(.init(nodeID: target, properties: ["common.metadata": Self.nullMetadata]))
        try document.apply(operation.normalized(in: document))
        let reread = try Self.reread(document)
        #expect(reread.node(id: target) == document.node(id: target))
    }

    @Test("An inserted node holding a null dash is held as its file is read back", arguments: ["node", "ref", "override"])
    func insertedNull(shape: String) throws {
        let document = try Self.plainRef()
        var metadata = PenMetadata(type: nil)
        metadata[woodcase: .strokeDash] = .null
        var inserted = try #require(document.node(id: shape == "node" ? "Rec01" : "Ref01"))
        inserted = PenNode(id: "New01", common: inserted.common, kind: inserted.kind, extras: inserted.extras)
        if shape == "override", case var .ref(data) = inserted.kind {
            data.descendants = ["Rec01": PenDescendantOverride(properties: ["metadata": Self.nullMetadata])]
            inserted.kind = .ref(data)
        } else {
            inserted.common.metadata = metadata.typedForWriting()
        }
        try document.apply(.insertNode(.init(node: inserted, parentID: nil, pageID: nil)))
        #expect(try Self.reread(document).node(id: "New01") == document.node(id: "New01"))
    }

    // MARK: - A dash among a ref's root overrides

    private static let rawDash = EditOperation.setProperties(.init(
        nodeID: "Ref01", properties: ["kind.rootOverrides": .dictionary(["strokeDash": .array([.int(3)])])]
    ))

    @Test("A raw write of a ref's root overrides naming the dash is the one the file keeps", arguments: [true, false])
    func rawRootOverrides(normalizing: Bool) throws {
        let document = try Self.plainRef(#","strokeDash":[9]"#)
        try document.apply(normalizing ? Self.rawDash.normalized(in: document) : Self.rawDash)
        #expect(document.node(id: "Ref01")?.common.metadata?[woodcase: .strokeDash] == .array([.int(3)]))
        #expect(try Self.reread(document).node(id: "Ref01") == document.node(id: "Ref01"))
    }

    @Test("A raw write of a ref's root overrides naming the dash undoes to the ref as it was")
    func rawRootOverridesUndo() throws {
        let document = try Self.plainRef(##","strokeDash":[9],"fill":"#FF0000""##)
        let before = try #require(document.node(id: "Ref01"))
        let steps = try document.granularInverse(of: Self.rawDash)
        try document.apply(Self.rawDash.normalized(in: document))
        #expect(document.node(id: "Ref01")?.common.metadata?[woodcase: .strokeDash] == .array([.int(3)]))
        for step in steps.reversed() {
            try document.apply(step.resolved(in: document))
        }
        #expect(document.node(id: "Ref01") == before)
    }

    @Test("A raw write of a ref's root overrides naming the dash reaches a peer")
    func rawRootOverridesReplicate() throws {
        let source = try Self.plainRef(#","strokeDash":[9]"#).materialize()
        let peerA = EditableDocument(from: source, peerID: PeerID(rawValue: "peerA"))
        let peerB = EditableDocument(from: source, peerID: PeerID(rawValue: "peerB"))
        try peerB.applyRemote(peerA.applyLocal(Self.rawDash))
        #expect(peerA.node(id: "Ref01")?.common.metadata?[woodcase: .strokeDash] == .array([.int(3)]))
        #expect(peerB.node(id: "Ref01") == peerA.node(id: "Ref01"))
    }
}
