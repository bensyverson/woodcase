//
//  VariantOverrideGuardTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A `variant` typed inside an instance's `descendants`, on a nested instance or inside slot
/// content, is judged like one on the instance itself (leaves wsJfAb, p1sVMs): refused when
/// newly said, passed when the file already holds it, and linted when it is already there.
@MainActor
struct VariantOverrideGuardTests {
    private static let set = #"""
    {"type":"variants","id":"set01","name":"Btn","reusable":{"size":["small","large"]},"children":[
      {"type":"frame","id":"vSmal","name":"S","reusable":{"size":"small"},"width":10,"height":10},
      {"type":"frame","id":"vLarg","name":"L","reusable":{"size":"large"},"width":20,"height":20}]},
    {"type":"frame","id":"Plain","name":"Plain","reusable":true,"width":5,"height":5},
    {"type":"frame","id":"Card1","name":"Card","reusable":true,"children":[
      {"type":"ref","id":"Btn01","name":"Button","ref":"set01"},
      {"type":"ref","id":"Pln01","name":"Pl","ref":"Plain"},
      {"type":"frame","id":"Body1","name":"Body","slot":["ref"],"width":50,"height":50}]}
    """#

    private func document(_ instance: String = #"{"type":"ref","id":"Inst1","name":"Inst","ref":"Card1"}"#) throws -> EditableDocument {
        try EditableDocument(from: PenParser.parse(#"{"version":"2.26","children":[\#(Self.set),\#(instance)]}"#))
    }

    private func json(_ text: String) throws -> AnyCodable {
        try JSONDecoder().decode(AnyCodable.self, from: Data(text.utf8))
    }

    private func override(_ key: String, _ properties: [String: String]) throws -> EditOperation {
        .overrideDescendant(EditOperation.OverrideDescendant(
            refNodeID: "Inst1", descendantID: key, properties: properties.mapValues { try! json($0) }
        ))
    }

    private func refusal(_ operation: EditOperation, in document: EditableDocument) -> VariantWriteRefusal? {
        do {
            try document.apply(operation)
            return nil
        } catch let EditingError.variantWriteRefused(_, reason) {
            return reason
        } catch {
            Issue.record("unexpected \(error)")
            return nil
        }
    }

    private static let undeclared = VariantWriteRefusal.undeclared(
        setID: "set01", axis: "size", value: "gone", declared: ["size": ["small", "large"]]
    )

    @Test("an override of a nested instance's variant must be declared by the set")
    func overrideUndeclared() throws {
        let document = try document()
        let operation = try override("Btn01", ["variant": #"{"size":"gone"}"#])
        #expect(refusal(operation, in: document) == Self.undeclared)
        guard case let .ref(data)? = document.nodes["Inst1"]?.kind else { return }
        #expect(data.descendants == nil)
    }

    @Test("an override of a nested instance's variant that the set declares is written")
    func overrideDeclared() throws {
        let document = try document()
        #expect(try refusal(override("Btn01", ["variant": #"{"size":"large"}"#]), in: document) == nil)
    }

    @Test("an override of a variant on a nested instance of a plain component is refused")
    func overridePlain() throws {
        let document = try document()
        #expect(try refusal(override("Pln01", ["variant": #"{"size":"large"}"#]), in: document) == .refNotASet(targetID: "Plain"))
    }

    @Test("an override that points the nested instance at another set judges against that set")
    func overrideRepoints() throws {
        let document = try document()
        let operation = try override("Pln01", ["ref": #""set01""#, "variant": #"{"size":"large"}"#])
        #expect(refusal(operation, in: document) == nil)
    }

    @Test("an override that clears the variant is not judged")
    func overrideClears() throws {
        let document = try document()
        #expect(try refusal(override("Btn01", ["variant": "{}"]), in: document) == nil)
    }

    @Test("an unchanged stale override passes while another property is overridden")
    func staleOverrideKept() throws {
        let document = try document(#"{"type":"ref","id":"Inst1","name":"Inst","ref":"Card1","descendants":{"Btn01":{"variant":{"size":"gone"}}}}"#)
        #expect(try refusal(override("Btn01", ["variant": #"{"size":"gone"}"#]), in: document) == nil)
        #expect(try refusal(override("Btn01", ["variant": #"{"size":"gone2"}"#]), in: document) != nil)
    }

    @Test("a ref inserted with a bad nested variant override is refused")
    func insertedWithOverride() throws {
        let document = try document()
        let node = try PenParser.parse(#"""
        {"version":"2.26","children":[{"type":"ref","id":"Inst2","name":"Inst","ref":"Card1","descendants":{"Btn01":{"variant":{"size":"gone"}}}}]}
        """#).allPageChildren[0]
        #expect(refusal(.insertNode(.init(node: node, pageID: nil)), in: document) == Self.undeclared)
    }

    @Test("a carried copy of a ref holding a stale nested override passes")
    func carriedStaleOverride() throws {
        let document = try document(#"{"type":"ref","id":"Inst1","name":"Inst","ref":"Card1","descendants":{"Btn01":{"variant":{"size":"gone"}}}}"#)
        var copy = try #require(document.nodes["Inst1"])
        copy = PenNode(id: "Inst2", common: copy.common, kind: copy.kind)
        #expect(refusal(.insertNode(.init(node: copy, pageID: nil, origin: .carried)), in: document) == nil)
    }

    @Test("slot content with a bad variant is refused")
    func slotContentUndeclared() throws {
        let document = try document()
        let fill = #"[{"type":"ref","id":"Fill1","name":"F","ref":"set01","variant":{"size":"gone"}}]"#
        let operation = try override("Body1", ["children": fill])
        #expect(refusal(operation, in: document) == Self.undeclared)
    }

    @Test("slot content with a declared variant is written")
    func slotContentDeclared() throws {
        let document = try document()
        let fill = #"[{"type":"ref","id":"Fill1","name":"F","ref":"set01","variant":{"size":"large"}}]"#
        #expect(try refusal(override("Body1", ["children": fill]), in: document) == nil)
    }

    @Test("slot content that already holds a stale variant passes when its fill is rewritten")
    func slotContentStale() throws {
        let stale = #"""
        {"type":"ref","id":"Inst1","name":"Inst","ref":"Card1","descendants":{"Body1":{"children":
          [{"type":"ref","id":"Fill1","name":"F","ref":"set01","variant":{"size":"gone"}}]}}}
        """#
        let document = try document(stale)
        let fill = #"[{"type":"ref","id":"Fill1","name":"F2","ref":"set01","variant":{"size":"gone"}}]"#
        #expect(try refusal(override("Body1", ["children": fill]), in: document) == nil)
    }

    @Test("lint reports a stale override variant, nested or in slot content")
    func lintFindsStale() throws {
        let stale = #"""
        {"type":"ref","id":"Inst1","name":"Inst","ref":"Card1","descendants":{
          "Btn01":{"variant":{"size":"gone"}},
          "Body1":{"children":[{"type":"ref","id":"Fill1","name":"F","ref":"set01","variant":{"size":"huge"}}]}}}
        """#
        let report = try DocumentLinter.findings(in: document(stale))
        let messages = report.filter { $0.check == .variantUndeclared }.map(\.message)
        #expect(messages.contains { $0.contains("size=gone") }, "\(messages)")
        #expect(messages.contains { $0.contains("size=huge") }, "\(messages)")
    }
}
