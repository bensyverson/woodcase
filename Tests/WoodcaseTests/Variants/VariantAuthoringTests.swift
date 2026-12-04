//
//  VariantAuthoringTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// What an authored write may say about variants sets: making and extending them, and
/// the values a variant and a `ref` may ask for. A file that already holds anything
/// else still opens, and Pen reads it as it reads it (`variant-undeclared` in lint).
@MainActor
struct VariantAuthoringTests {
    private static let nodes = #"""
    {"type":"variants","id":"set01","name":"Chip","reusable":{"size":["s","l"]},"children":[
     {"type":"frame","id":"va","name":"A","reusable":{"size":"s"},"width":40,"height":20}]},
    {"type":"frame","id":"card1","name":"Card","reusable":true,"width":100,"height":100},
    {"type":"ref","id":"inst1","name":"Inst","ref":"set01"},
    {"type":"ref","id":"alias","name":"Alias","ref":"set01","reusable":true},
    {"type":"ref","id":"stale","name":"Stale","ref":"set01","variant":{"size":"huge"}}
    """#

    private static func editable() throws -> EditableDocument {
        try VariantFixture.editable(nodes)
    }

    private static func authored(_ json: String) throws -> PenNode {
        let decoder = JSONDecoder()
        decoder.userInfo[PenDecodingMode.userInfoKey] = PenDecodingMode.authoring
        return try decoder.decode(PenNode.self, from: Data(json.utf8))
    }

    private static func write(_ id: String, _ path: String, _ value: AnyCodable, in editable: EditableDocument) throws {
        try editable.apply(.setProperties(.init(nodeID: id, properties: [path: value])))
    }

    private static func insert(_ json: String, under parent: String?, in editable: EditableDocument) throws {
        try editable.apply(.insertNode(.init(node: authored(json), parentID: parent, pageID: nil)))
    }

    private static func refusal(_ body: () throws -> Void) -> VariantWriteRefusal? {
        do {
            try body()
            return nil
        } catch let EditingError.variantWriteRefused(_, reason) {
            return reason
        } catch {
            Issue.record("unexpected error \(error)")
            return nil
        }
    }

    @Test("An authored subtree builds a two-axis set")
    func authorsASet() throws {
        let editable = try Self.editable()
        try Self.insert(#"""
        {"id":"btn","name":"Button","type":"variants","reusable":{"size":["s","l"],"tone":["red","blue"]},"children":[
         {"id":"b1","name":"SmallRed","type":"frame","reusable":{"size":"s","tone":"red"}},
         {"id":"b2","name":"Rest","type":"frame","reusable":true}]}
        """#, under: nil, in: editable)
        #expect(editable.nodes["btn"]?.kind.typeName == "variants")
        #expect(editable.nodes["b1"]?.common.reusable == .variantValues(["size": "s", "tone": "red"]))
    }

    @Test("Axis values belong on a variant inside a set, and axes on the set")
    func misplaced() throws {
        let editable = try Self.editable()
        #expect(Self.refusal { try Self.write("card1", "common.reusable", .dictionary(["size": .string("s")]), in: editable) } == .valuesOutsideSet)
        #expect(Self.refusal { try Self.write("card1", "common.reusable", .dictionary(["size": .array([.string("s")])]), in: editable) } == .axesOutsideSet)
        #expect(Self.refusal { try Self.write("set01", "common.reusable", .bool(true), in: editable) } == .setTakesAxes)
        #expect(Self.refusal { try Self.insert(#"{"id":"x","name":"X","type":"frame","reusable":{"size":"s"}}"#, under: nil, in: editable) } == .valuesOutsideSet)
        #expect(Self.refusal { try Self.insert(#"{"id":"y","name":"Y","type":"frame","reusable":{"size":"s"}}"#, under: "card1", in: editable) } == .valuesOutsideSet)
    }

    @Test("A set's axes each list distinct values")
    func axisValues() throws {
        let editable = try Self.editable()
        #expect(Self.refusal { try Self.write("set01", "common.reusable", .dictionary(["size": .array([])]), in: editable) } == .emptyAxis("size"))
        #expect(
            Self.refusal { try Self.write("set01", "common.reusable", .dictionary(["size": .array([.string("s"), .string("s")])]), in: editable) }
                == .repeatedValue(axis: "size", value: "s")
        )
    }

    @Test("A variant asks only for what its set declares")
    func undeclaredVariantValues() throws {
        // Declared values pass, and so does a set that takes a new one.
        do {
            let editable = try Self.editable()
            try Self.insert(#"{"id":"vb","name":"B","type":"frame","reusable":{"size":"l"}}"#, under: "set01", in: editable)
            try Self.write("set01", "common.reusable", .dictionary(["size": .array([.string("s"), .string("l"), .string("xl")])]), in: editable)
            try Self.insert(#"{"id":"vc","name":"C","type":"frame","reusable":{"size":"xl"}}"#, under: "set01", in: editable)
            try Self.write("vc", "common.reusable", .dictionary(["size": .string("s")]), in: editable)
            #expect(editable.nodes["vc"]?.common.reusable == .variantValues(["size": "s"]))
        }
        // What a file already holds does not stop an unrelated write.
        do {
            let editable = try Self.editable()
            try Self.write("stale", "common.x", .int(4), in: editable)
            try Self.write("set01", "common.reusable", .dictionary(["size": .array([.string("l")])]), in: editable)
            try Self.write("va", "kind.width", .int(41), in: editable)
            #expect(editable.nodes["va"]?.common.reusable == .variantValues(["size": "s"]))
        }
        let editable = try Self.editable()
        let declared = ["size": ["s", "l"]]
        #expect(
            Self.refusal { try Self.write("va", "common.reusable", .dictionary(["size": .string("xl")]), in: editable) }
                == .undeclared(setID: "set01", axis: "size", value: "xl", declared: declared)
        )
        #expect(
            Self.refusal { try Self.insert(#"{"id":"z","name":"Z","type":"frame","reusable":{"tone":"red"}}"#, under: "set01", in: editable) }
                == .undeclared(setID: "set01", axis: "tone", value: "red", declared: declared)
        )
        #expect(
            Self.refusal {
                try Self.insert(#"{"id":"w","name":"W","type":"variants","reusable":{"a":["1"]},"children":[{"id":"w1","name":"One","type":"frame","reusable":{"a":"2"}}]}"#, under: nil, in: editable)
            } == .undeclared(setID: "w", axis: "a", value: "2", declared: ["a": ["1"]])
        )
    }

    @Test("A ref asks only for what the set it draws declares")
    func refVariantRefused() throws {
        // Declared values are written, replaced and cleared; a ref ahead of its component passes.
        do {
            let editable = try Self.editable()
            for target in ["inst1", "alias"] {
                try Self.write(target, "kind.variant", .dictionary(["size": .string("l")]), in: editable)
                guard case let .ref(data) = try #require(editable.nodes[target]).kind else { return }
                #expect(data.variant == ["size": "l"])
                try Self.write(target, "kind.variant", .null, in: editable)
            }
        }
        do {
            let editable = try Self.editable()
            try Self.insert(#"{"id":"r4","name":"R4","type":"ref","ref":"later","variant":{"size":"s"}}"#, under: nil, in: editable)
            #expect(editable.nodes["r4"] != nil)
        }
        let editable = try Self.editable()
        let declared = ["size": ["s", "l"]]
        let huge: AnyCodable = .dictionary(["size": .string("huge")])
        #expect(Self.refusal { try Self.write("inst1", "kind.variant", huge, in: editable) } == .undeclared(setID: "set01", axis: "size", value: "huge", declared: declared))
        #expect(Self.refusal { try Self.write("alias", "kind.variant", huge, in: editable) } == .undeclared(setID: "set01", axis: "size", value: "huge", declared: declared))
        #expect(
            Self.refusal { try Self.insert(#"{"id":"r1","name":"R","type":"ref","ref":"card1","variant":{"size":"s"}}"#, under: nil, in: editable) }
                == .refNotASet(targetID: "card1")
        )
        #expect(
            Self.refusal { try Self.insert(#"{"id":"r2","name":"R2","type":"ref","ref":"va","variant":{"size":"s"}}"#, under: nil, in: editable) }
                == .refToVariant(setID: "set01")
        )
    }

    @Test("A ref added beside the set it names is checked against it")
    func refInTheSameSubtree() throws {
        let editable = try Self.editable()
        let reason = Self.refusal {
            try Self.insert(#"""
            {"id":"grp","name":"G","type":"frame","children":[
             {"id":"s2","name":"S2","type":"variants","reusable":{"a":["1"]},"children":[{"id":"s2a","name":"One","type":"frame","reusable":true}]},
             {"id":"r3","name":"R3","type":"ref","ref":"s2","variant":{"a":"9"}}]}
            """#, under: nil, in: editable)
        }
        #expect(reason == .undeclared(setID: "s2", axis: "a", value: "9", declared: ["a": ["1"]]))
    }

    @Test("`common.reusable` says it takes axes and axis values")
    func shape() throws {
        let signature = try #require(NodePropertyCodec.shape(of: "reusable")).signature
        #expect(signature.contains("{axis: value}"))
        #expect(signature.contains("{axis: [value, …]}"))
    }
}
