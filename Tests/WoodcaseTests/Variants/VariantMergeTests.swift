//
//  VariantMergeTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A node turning into a variants set, or out of one, is a change of type to every
/// reader of changes: the merge, the normalized operation, the loop rule.
@MainActor
struct VariantMergeTests {
    private static func merged(base: String, ours: String, theirs: String) throws -> (EditableDocument, MergeResult) {
        let ours = try VariantFixture.editable(ours)
        let result = try DocumentMerge.merge(
            base: VariantFixture.editable(base), ours: ours, theirs: VariantFixture.editable(theirs)
        )
        let out = EditableDocument(from: ours.materialize())
        // As a session applies a merge: a file's content is no authored write.
        try out.replayingSettledState {
            for operation in result.operations {
                try out.apply(operation)
            }
        }
        return (out, result)
    }

    private static func gap(_ value: Int, on nodes: String) -> String {
        nodes.replacingOccurrences(of: #""name":"Chip","#, with: #""name":"Chip","gap":\#(value),"#)
    }

    @Test("A frame and a set holding the same keys differ in type", arguments: [true, false])
    func diffSeesTheRole(toSet: Bool) {
        let frame = PenNode.Kind.frame(PenNode.FrameData(gap: .literal(1)))
        let set = PenNode.Kind.frame(PenNode.FrameData(gap: .literal(1), role: .variants))
        let paths = PropertyDiff.diffKind(old: toSet ? frame : set, new: toSet ? set : frame)
        #expect(paths.contains("kind.type"))
    }

    @Test("A frame the file made a set, beside a local change to it, is a type conflict")
    func retypeToSet() throws {
        let (out, result) = try Self.merged(
            base: Self.gap(1, on: VariantFixture.plainFrame),
            ours: Self.gap(2, on: VariantFixture.plainFrame),
            theirs: Self.gap(1, on: VariantFixture.set)
        )
        #expect(out.nodes["set01"]?.kind.typeName == "frame")
        #expect(result.conflicts.map(\.subject) == [.nodeType(nodeID: "set01")])
    }

    @Test("A merge follows a type change alone, with no other key differing", arguments: [true, false])
    func retypeAlone(toSet: Bool) throws {
        let frame = VariantFixture.plainFrame
        let set = VariantFixture.set.replacingOccurrences(of: #","reusable":{"s":["a","b"]}"#, with: "")
        let (base, theirs) = toSet ? (frame, set) : (set, frame)
        let (out, _) = try Self.merged(base: base, ours: base, theirs: Self.gap(3, on: theirs))
        #expect(out.nodes["set01"]?.kind.typeName == (toSet ? "variants" : "frame"))
        let (local, _) = try Self.merged(base: base, ours: Self.gap(2, on: base), theirs: theirs)
        #expect(local.nodes["set01"] != nil)
    }

    @Test("Writing an axis map that would close a loop is refused")
    func loopThroughAxisMapRefused() throws {
        let document = try VariantFixture.editable(
            #"{"type":"frame","id":"compA","reusable":true,"children":[{"type":"ref","id":"inX","ref":"compX"}]},"#
                + #"{"type":"frame","id":"compX","children":[{"type":"ref","id":"inA","ref":"compA"}]}"#
        )
        #expect(throws: EditingError.self) {
            try document.apply(.setProperties(.init(
                nodeID: "compX", properties: ["common.reusable": .dictionary(["s": .string("a")])]
            )))
        }
    }

    @Test("An axis map the file writes that would close a loop is left out")
    func loopThroughAxisMapLeftOut() throws {
        func nodes(_ reusable: String) -> String {
            #"{"type":"frame","id":"compA","reusable":true,"children":[{"type":"ref","id":"inX","ref":"compX"}]},"#
                + #"{"type":"frame","id":"compX"\#(reusable),"children":[{"type":"ref","id":"inA","ref":"compA"}]}"#
        }
        let (out, result) = try Self.merged(base: nodes(""), ours: nodes(""), theirs: nodes(#","reusable":{"s":"a"}"#))
        #expect(out.componentLoops.isEmpty)
        #expect(result.conflicts.map(\.subject) == [.property(nodeID: "compX", path: "common.reusable")])
    }
}
