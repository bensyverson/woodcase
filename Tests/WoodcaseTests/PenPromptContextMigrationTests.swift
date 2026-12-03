//
//  PenPromptContextMigrationTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Format 2.22 removed the `prompt` and `context` node types. Reading an older file turns
/// each into a note, the way Pen 0.3.22 does: colored `#AEDEFF` or `#DBDEE1`, its `model`
/// gone, with the Run queue's `woodcase.state` and `woodcase.requestedBy` gone too.
struct PenPromptContextMigrationTests {
    // MARK: - Helpers

    /// One node of the given type, as a file writes it, carrying everything it can.
    private static func fullNode(_ type: String, id: String) -> String {
        """
        {"id": "\(id)", "type": "\(type)", "name": "N\(id)", "x": 10, "y": 20, "width": 300, "height": 120,
         "content": "Hello **\(id)**", "model": "claude-x", "context": "entity guidance",
         "rotation": 10, "opacity": 0.5, "flipX": true, "layoutPosition": "absolute", "theme": {"mode": "dark"},
         "fontFamily": "Inter", "fontSize": 22, "textAlign": "center", "href": "https://x.y",
         "futureKey": {"a": 1},
         "metadata": {"type": "woodcase", "other": 1,
                      "woodcase": {"state": "queued", "requestedBy": "ben", "author": "ana", "leaf": "L1"}}}
        """
    }

    private func parse(
        _ children: String, version: String? = "2.21", diagnostics: PenDiagnosticCollector? = nil
    ) throws -> PenDocument {
        let declared = version.map { #""version": "\#($0)", "# } ?? ""
        return try PenParser.parse("{\(declared)\"children\": [\(children)]}", diagnostics: diagnostics)
    }

    /// The first page's nodes as the file Woodcase would write holds them.
    private func written(_ document: PenDocument) throws -> [[String: AnyCodable]] {
        let tree = try JSONDecoder().decode([String: AnyCodable].self, from: PenParser.encode(document))
        guard case let .array(pages)? = tree["children"], case let .array(children)? = object(pages.first)?["children"]
        else { return [] }
        return children.compactMap(object)
    }

    private func object(_ value: AnyCodable?) -> [String: AnyCodable]? {
        if case let .dictionary(object)? = value {
            return object
        }
        return nil
    }

    private func woodcase(_ node: [String: AnyCodable]) -> [String: AnyCodable]? {
        object(object(node["metadata"])?["woodcase"])
    }

    // MARK: - Nodes

    @Test("A prompt becomes a blue note and a context a gray one, keeping everything but model and run state",
          arguments: [("prompt", "#AEDEFF"), ("context", "#DBDEE1")])
    func becomesANote(type: String, tint: String) throws {
        let node = try #require(try written(parse(Self.fullNode(type, id: "A1"))).first)

        #expect(node["type"] == "note")
        #expect(node["model"] == nil)
        #expect(node["color"] == .string(tint))
        #expect(woodcase(node) == ["author": "ana", "leaf": "L1"])
        #expect(object(node["metadata"])?["other"] == 1)
        #expect(node["id"] == "A1")
        #expect(node["name"] == "NA1")
        #expect(node["x"] == 10)
        #expect(node["y"] == 20)
        #expect(node["width"] == 300)
        #expect(node["height"] == 120)
        #expect(node["content"] == "Hello **A1**")
        #expect(node["context"] == "entity guidance")
        #expect(node["rotation"] == 10)
        #expect(node["opacity"] == 0.5)
        #expect(node["flipX"] == true)
        #expect(node["layoutPosition"] == "absolute")
        #expect(node["theme"] == .dictionary(["mode": "dark"]))
        #expect(node["fontFamily"] == "Inter")
        #expect(node["fontSize"] == 22)
        #expect(node["textAlign"] == "center")
        #expect(node["href"] == "https://x.y")
        #expect(node["futureKey"] == .dictionary(["a": 1]))
    }

    @Test("A node with no metadata gains the color and no metadata")
    func noMetadata() throws {
        let node = try #require(try written(parse(#"{"id": "P", "type": "prompt", "content": "a"}"#)).first)
        #expect(node["color"] == "#AEDEFF")
        #expect(node["metadata"] == nil)
    }

    @Test("Every version below 2.22 migrates, a file declaring none included",
          arguments: [nil, "2.8", "2.10", "2.17", "2.19", "2.20", "2.21"] as [String?])
    func everyOlderVersion(version: String?) throws {
        let document = try parse(
            #"{"id": "P", "type": "prompt", "content": "a", "model": "m"}, {"id": "C", "type": "context"}"#,
            version: version
        )
        #expect(document.firstPageChildren.map(\.kind.typeName) == ["note", "note"])
        #expect(document.version == PenDocument.currentFormatVersion)
        #expect(try written(document).allSatisfy { $0["model"] == nil })
    }

    @Test("A file declaring 2.22 or later keeps such a node as it wrote it", arguments: ["2.22", "2.26"])
    func newerFilesKeepTheNode(version: String) throws {
        let document = try parse(Self.fullNode("prompt", id: "A1"), version: version)
        let node = try #require(try written(document).first)
        #expect(node["type"] == "prompt")
        #expect(node["model"] == "claude-x")
        #expect(node["futureKey"] == .dictionary(["a": 1]))
        #expect(woodcase(node)?["state"] == "queued")
        #expect(woodcase(node)?["requestedBy"] == "ben")
        #expect(woodcase(node)?["tint"] == nil)
        guard case .unknown = document.firstPageChildren.first?.kind else {
            Issue.record("A removed type is not modeled; the node is kept as an unknown one")
            return
        }
        #expect(document.version == PenDocument.currentFormatVersion)
    }

    @Test("Nodes nested in a frame migrate; a metadata type that reads prompt converts nothing")
    func nested() throws {
        let document = try parse("""
        {"id": "F", "type": "frame", "metadata": {"type": "context", "model": "m"}, "children": [
            {"id": "G", "type": "frame", "children": [{"id": "P", "type": "prompt", "model": "m"}]}]}
        """)
        let outer = try #require(try written(document).first)
        #expect(outer["type"] == "frame")
        #expect(outer["metadata"] == .dictionary(["type": "context", "model": "m"]))
        guard case let .array(inner)? = outer["children"], case let .array(leaves)? = object(inner.first)?["children"]
        else {
            Issue.record("The frames lost their children")
            return
        }
        #expect(object(leaves.first)?["type"] == "note")
        #expect(object(leaves.first)?["model"] == nil)
    }

    @Test("The old bare spellings of a post-it's state and requestedBy are dropped too")
    func oldSpellings() throws {
        let node = try #require(try written(parse(
            #"{"id": "P", "type": "prompt", "metadata": {"type": "postit", "state": "done", "requestedBy": "b", "author": "a"}}"#
        )).first)
        let metadata = try #require(object(node["metadata"]))
        #expect(metadata["state"] == nil)
        #expect(metadata["requestedBy"] == nil)
        #expect(woodcase(node)?["state"] == nil)
        #expect(woodcase(node)?["requestedBy"] == nil)
        #expect(node["color"] == "#AEDEFF")
        #expect(woodcase(node)?["tint"] == nil)
        #expect(PenPostIt.Metadata(PenMetadata(object: metadata))?.author == "a")

        // A bare state on metadata that is not Woodcase's is someone else's, and stays.
        let foreign = try #require(try written(parse(
            #"{"id": "Q", "type": "prompt", "metadata": {"type": "other", "state": "x", "requestedBy": "y"}}"#
        )).first)
        #expect(foreign["type"] == "note")
        #expect(object(foreign["metadata"])?["state"] == "x")
        #expect(object(foreign["metadata"])?["requestedBy"] == "y")
    }

    // MARK: - Instances

    private static let component = """
    {"id": "Fr", "type": "frame", "reusable": true, "children": [
        {"id": "Pr", "type": "prompt", "content": "base", "model": "m"},
        {"id": "Tx", "type": "text", "content": "t"},
        {"id": "Slot", "type": "frame", "slot": []}]}
    """

    private func descendants(_ patches: String, version: String = "2.21") throws -> [String: AnyCodable] {
        let document = try parse(
            Self.component + #", {"id": "Rf", "type": "ref", "ref": "Fr", "descendants": {\#(patches)}}"#,
            version: version
        )
        return try #require(try object(written(document).last?["descendants"]))
    }

    @Test("An override of a migrated node loses model and run state, keeping the component's color; others are untouched")
    func propertyPatch() throws {
        let patches = try descendants("""
        "Pr": {"content": "over", "model": "r",
               "metadata": {"type": "woodcase", "woodcase": {"state": "done", "requestedBy": "a", "author": "z"}}},
        "Tx": {"content": "over", "model": "r"}
        """)
        let patch = try #require(object(patches["Pr"]))
        #expect(patch["content"] == "over")
        #expect(patch["model"] == nil)
        #expect(woodcase(patch) == ["author": "z"])
        #expect(patch["color"] == nil)
        #expect(object(patches["Tx"])?["model"] == "r")
        #expect(object(patches["Tx"])?["metadata"] == nil)
    }

    @Test("A replacement object and slot content migrate")
    func replacementsAndSlotContent() throws {
        let patches = try descendants("""
        "Pr": {"id": "Rep", "type": "prompt", "content": "rep", "model": "r"},
        "Slot": {"children": [{"id": "S1", "type": "context", "content": "s"}]}
        """)
        let replacement = try #require(object(patches["Pr"]))
        #expect(replacement["type"] == "note")
        #expect(replacement["model"] == nil)
        #expect(replacement["color"] == "#AEDEFF")
        guard case let .array(children)? = object(patches["Slot"])?["children"] else {
            Issue.record("The slot lost its content")
            return
        }
        #expect(object(children.first)?["type"] == "note")
        #expect(object(children.first)?["color"] == "#DBDEE1")
    }

    @Test("A patch whose id another node of a kept type also carries is left as written")
    func ambiguousPatchTarget() throws {
        let document = try parse(Self.component + """
        , {"id": "Other", "type": "frame", "reusable": true, "children": [{"id": "S1", "type": "text", "content": "t"}]},
        {"id": "Rf", "type": "ref", "ref": "Fr", "descendants": {
            "Slot": {"children": [{"id": "S1", "type": "context", "content": "s"}]}}},
        {"id": "Ro", "type": "ref", "ref": "Other", "descendants": {
            "S1": {"model": "r", "metadata": {"type": "woodcase", "woodcase": {"state": "done"}}}}}
        """)
        let patch = try #require(try object(object(written(document).last?["descendants"])?["S1"]))
        #expect(patch["model"] == "r")
        #expect(woodcase(patch) == ["state": "done"])
    }

    // MARK: - Diagnostics

    @Test("What is dropped is named, with the node it came from")
    func diagnostics() throws {
        let diagnostics = PenDiagnosticCollector()
        _ = try parse(Self.fullNode("prompt", id: "A1"), diagnostics: diagnostics)
        let dropped = diagnostics.diagnostics.filter { $0.nodeID == "A1" }
        #expect(dropped.count == 1)
        let message = dropped.first?.message ?? ""
        for word in ["prompt", "note", "claude-x", "queued", "ben"] {
            #expect(message.contains(word), "\(word) is missing from: \(message)")
        }
    }

    @Test("A tint the node already carried is replaced and named")
    func replacedTint() throws {
        let diagnostics = PenDiagnosticCollector()
        let document = try parse(
            ##"{"id": "P", "type": "prompt", "metadata": {"woodcase": {"tint": "#123456"}}}"##, diagnostics: diagnostics
        )
        #expect(try written(document).first?["color"] == "#AEDEFF")
        #expect(try written(document).first.flatMap(woodcase)?["tint"] == nil)
        #expect(diagnostics.diagnostics.contains { $0.message.contains("#123456") })
    }

    @Test("A node with nothing to drop is converted with a notice, not silently")
    func nothingDropped() throws {
        let diagnostics = PenDiagnosticCollector()
        _ = try parse(#"{"id": "C", "type": "context", "content": "a"}"#, diagnostics: diagnostics)
        #expect(diagnostics.diagnostics.contains { $0.nodeID == "C" && $0.message.contains("note") })
    }

    // MARK: - Migrating a file

    @Test("A file holding a prompt or context is rewritten; the context string is no such node")
    func fileNeedsMigrating() throws {
        let data = Data(#"{"version": "2.21", "children": [{"id": "P", "type": "prompt"}]}"#.utf8)
        let outcome = try PenFileMigrator.migrate(data)
        #expect(!outcome.wasAlreadyCurrent)
        #expect(String(decoding: outcome.data, as: UTF8.self).contains(#""type": "note""#))
        #expect(try PenFileMigrator.migrate(outcome.data).wasAlreadyCurrent)

        let lookalikes = Data("""
        {"version": "2.21", "children": [
            {"id": "F", "type": "frame", "context": "context", "name": "prompt"},
            {"id": "G", "type": "frame", "metadata": {"type": "prompt"}}]}
        """.utf8)
        #expect(!PenPromptContextMigrationRule().rewrites(lookalikes, declaring: "2.21"))
    }

    // MARK: - The model

    @Test("The model has no prompt or context node type, and a current file cannot be authored with one",
          arguments: ["prompt", "context"])
    func noNodeType(type: String) {
        #expect(PenNode.NodeType(rawValue: type) == nil)
    }

    @Test("A note's state takes only a comment's spellings, and requestedBy is no key")
    func noRunQueueKeys() {
        #expect(PenMetadata.WoodcaseKey(rawValue: "requestedBy") == nil)
        #expect(PenMetadata.WoodcaseKey.state.spellings == ["open", "resolved"])
    }
}
