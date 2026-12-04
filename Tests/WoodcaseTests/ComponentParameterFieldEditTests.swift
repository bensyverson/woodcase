//
//  ComponentParameterFieldEditTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// The editing verbs write the parameters a component declares with `@field` and with an
/// empty path (the root), as codegen reads them (``PropPath``).
@MainActor
struct ComponentParameterFieldEditTests {
    private static let json = """
    {"version":"2.26","children":[
     {"id":"S1","name":"Screen","type":"frame","x":0,"y":0,"width":400,"height":300,"layout":"vertical","children":[
       {"id":"P1","name":"Plain","type":"ref","ref":"Row"}]},
     {"id":"Row","name":"Row","type":"frame","x":0,"y":400,"reusable":true,"width":200,"height":40,"layout":"horizontal","fill":"#FFFFFF",
      "metadata":{"type":"component","_props":{"background":"","score":"Score","scoreTint":"Score@fill"}},
      "children":[{"id":"Sc","name":"Score","type":"text","content":"5","fill":"#222222"}]}]}
    """

    private struct CopyIsNotAnInstance: Error {}

    private func document() throws -> EditableDocument {
        try EditableDocument(from: PenParser.parse(Data(Self.json.utf8)))
    }

    @Test("override of a root parameter writes the instance's own fill")
    func overrideRoot() throws {
        let document = try document()
        let target = try #require(NodeAddress("Screen/Plain"))
        _ = try BatchApplier.applyOne(
            .override(BatchOperation.OverrideOp(target: target, props: ["background": .string("#FF0000")])), to: document
        )
        guard case let .ref(data) = try #require(document.node(id: "P1")).kind else {
            Issue.record("not an instance")
            return
        }
        #expect(data.rootOverrides?["fill"] != nil)
        #expect(data.descendants?["Row"] == nil)
    }

    @Test("cp with an @fill parameter colors the copy's node")
    func copyField() throws {
        let document = try document()
        let copy = try copied(["scoreTint": .string("#00FF00")], in: document)
        #expect(copy.descendants?["Sc"]?.properties["fill"] != nil)
    }

    @Test("a parameter's address is the key a cp writes the long way")
    func address() throws {
        let parameters = try document().parameters(ofComponent: "Row")
        #expect(parameters.first { $0.name == "scoreTint" }?.address == "Score/kind.fills")
        #expect(parameters.first { $0.name == "background" }?.address == "kind.fills")
        #expect(parameters.first { $0.name == "score" }?.address == "Score/kind.content")
    }

    /// The instance a `cp` of the component with `props` adds to the screen.
    private func copied(_ props: [String: AnyCodable], in document: EditableDocument) throws -> PenNode.RefData {
        let source = try #require(NodeAddress("Row"))
        let parent = try #require(NodeAddress("Screen"))
        _ = try BatchApplier.applyOne(
            .cp(BatchOperation.CopyOp(source: source, parent: parent, props: props)), to: document
        )
        let id = try #require(document.childIDs(of: "S1").last)
        guard case let .ref(data) = try #require(document.node(id: id)).kind else {
            throw CopyIsNotAnInstance()
        }
        return data
    }
}
