//
//  VariantChoiceReviewProbeTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Review probes for ``VariantChoice``: a pick, planned through the routed planner and
/// applied, draws the variant it asks for — read off the expansion, not off what was written.
@MainActor
struct VariantChoiceReviewProbeTests {
    private static let set = #"""
    {"type":"variants","id":"btn","name":"Button","reusable":{"tone":["red","blue"],"size":["s","l"]},"children":[
     {"type":"frame","id":"sr","name":"SR","reusable":{"size":"s","tone":"red"},"width":10,"height":10},
     {"type":"frame","id":"sb","name":"SB","reusable":{"size":"s","tone":"blue"},"width":20,"height":10},
     {"type":"frame","id":"lr","name":"LR","reusable":{"size":"l","tone":"red"},"width":30,"height":10},
     {"type":"frame","id":"lb","name":"LB","reusable":{"size":"l","tone":"blue"},"width":40,"height":10}]}
    """#

    private static func widths(of id: String, in document: EditableDocument) -> [Double] {
        let (expanded, _) = document.expandedDocument()
        var found: [Double] = []
        var pending = expanded.allPageChildren
        while let node = pending.popLast() {
            let tail = node.id.hasPrefix(id + "/") ? node.id.dropFirst(id.count + 1) : nil
            if node.id == id || tail.map({ !$0.contains("/") }) == true, let data = try? JSONEncoder().encode(node),
               let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let width = object["width"] as? Double
            {
                found.append(width)
            }
            pending += node.kind.inlineChildren
        }
        return found
    }

    private static func pick(
        _ value: String, axis: String, on id: String, in document: EditableDocument
    ) throws -> VariantChoice {
        let choice = try #require(document.variantChoice(ofInstance: id))
        let plan = try EditPlanner.plan(
            .set(choice.writes(choosing: value, forAxis: axis)), routedAt: .node(id: id), in: document
        )
        for operation in plan.operations {
            try document.apply(operation)
        }
        return try #require(document.variantChoice(ofInstance: id))
    }

    @Test("A pick on a ref to one variant draws the picked variant in the expansion")
    func variantRefDraws() throws {
        let document = try VariantFixture.editable(Self.set + #","# + #"{"type":"ref","id":"i","ref":"lb"}"#)
        let after = try Self.pick("red", axis: "tone", on: "i", in: document)
        #expect(after.drawnVariantID == "lr")
        #expect(Self.widths(of: "i", in: document) == [30])
    }

    @Test("A pick through an alias of one variant draws the picked variant")
    func aliasOfVariantDraws() throws {
        let document = try VariantFixture.editable(Self.set + #"""
        ,{"type":"ref","id":"al","name":"Al","ref":"sb","reusable":true},
        {"type":"ref","id":"i","ref":"al"}
        """#)
        let after = try Self.pick("l", axis: "size", on: "i", in: document)
        #expect(after.drawnVariantID == "lb")
        #expect(Self.widths(of: "i", in: document) == [40])
    }

    @Test("A pick of a value the set does not declare is refused by the planner, as the doc says")
    func undeclaredPickRefused() throws {
        let document = try VariantFixture.editable(Self.set + #","# + #"{"type":"ref","id":"i","ref":"btn"}"#)
        let choice = try #require(document.variantChoice(ofInstance: "i"))
        #expect(throws: (any Error).self) {
            let plan = try EditPlanner.plan(
                .set(choice.writes(choosing: "huge", forAxis: "size")), routedAt: .node(id: "i"), in: document
            )
            for operation in plan.operations {
                try document.apply(operation)
            }
        }
    }

    @Test("A pick of an undeclared value on a ref to one variant is refused, leaving the ref alone")
    func undeclaredPickOnVariantRefRefused() throws {
        let document = try VariantFixture.editable(Self.set + #","# + #"{"type":"ref","id":"i","ref":"lb"}"#)
        let choice = try #require(document.variantChoice(ofInstance: "i"))
        do {
            let plan = try EditPlanner.plan(
                .set(choice.writes(choosing: "huge", forAxis: "size")), routedAt: .node(id: "i"), in: document
            )
            for operation in plan.operations {
                try document.apply(operation)
            }
            Issue.record("the pick was written")
        } catch {}
        guard case let .ref(data)? = document.node(id: "i")?.kind else { return }
        #expect(data.ref == "lb")
    }

    @Test("A pick on an imported set's instance plans and draws the picked variant")
    func importedPicksPlan() throws {
        let library = try PenParser.parse(Data(#"""
        {"version":"2.26","children":[
         {"type":"variants","id":"kit","name":"Kit","reusable":{"size":["s","l"]},"children":[
          {"type":"frame","id":"ks","name":"S","reusable":{"size":"s"},"width":10,"height":10},
          {"type":"frame","id":"kl","name":"L","reusable":{"size":"l"},"width":20,"height":10}]}]}
        """#.utf8))
        for instance in ["useSet", "useVariant"] {
            let document = try EditableDocument(from: PenParser.parse(Data(#"""
            {"version":"2.26","imports":{"L":"lib.pen"},"children":[
             {"type":"ref","id":"useSet","ref":"L:kit","variant":{"size":"l"}},
             {"type":"ref","id":"useVariant","ref":"L:kl"}]}
            """#.utf8)))
            document.readContext = PenReadContext(libraries: PenLibraries(documents: ["lib.pen": library]))
            let after = try Self.pick("s", axis: "size", on: instance, in: document)
            #expect(after.drawnVariantID == "L:ks", "\(instance)")
            #expect(after.reach == .set, "\(instance)")
            #expect(Self.widths(of: instance, in: document) == [10], "\(instance)")
        }
    }

    @Test("A nested instance's choice, written as an override through the routed planner, draws the pick")
    func nestedPickDraws() throws {
        let document = try VariantFixture.editable(Self.set + #"""
        ,{"type":"frame","id":"card","name":"Card","reusable":true,"width":100,"height":100,"children":[
          {"type":"ref","id":"inner","name":"Inner","ref":"lb"}]},
        {"type":"ref","id":"o","ref":"card"}
        """#)
        let inspection = try #require(document.inspect(.instanceDescendant(refID: "o", descendantKey: "inner")))
        guard case let .ref(data)? = inspection.sourceNode?.kind else {
            Issue.record("o/inner is no ref")
            return
        }
        let choice = try #require(document.variantChoice(of: data))
        #expect(choice.reach == .variant || choice.reach == .set)
        let writes = choice.writes(choosing: "red", forAxis: "tone")
        let plan = try EditPlanner.plan(.set(writes), routedAt: inspection.address, in: document)
        for operation in plan.operations {
            try document.apply(operation)
        }
        #expect(Self.widths(of: "o/inner", in: document) == [30])
    }
}
