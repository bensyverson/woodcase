//
//  ComponentLoopRewriteMergeTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A rewrite the component-loop rule leaves out takes only the part of the node that
/// closes the loop: every other change the file made to that node comes in.
@MainActor
struct ComponentLoopRewriteMergeTests {
    private typealias Fixture = PageMergeFixture

    /// `compA` holds an instance of nothing yet; `compB` holds `inst`, an instance of
    /// `compC`, and `box`, a frame holding `text`.
    private static func base() throws -> EditableDocument {
        try Fixture.document(Fixture.page("pa", [
            Fixture.component("compA"),
            Fixture.component("compB", [
                Fixture.ref("inst", "compC"),
                Fixture.frame("box", [Fixture.rect("text")]),
            ]),
            Fixture.component("compC", [Fixture.rect("one"), Fixture.frame("slot")]),
            Fixture.frame("holder"),
        ]))
    }

    /// Ours gives `compA` an instance of `compB`, so anything theirs makes `compB`
    /// render `compA` with closes a loop.
    private static func merge(
        theirs edit: (EditableDocument) throws -> Void,
        ours more: (EditableDocument) throws -> Void = { _ in }
    ) throws -> (merged: EditableDocument, result: MergeResult) {
        let base = try base()
        let ours = EditableDocument(from: base.materialize())
        try ours.apply(.insertNode(EditOperation.InsertNode(
            node: PenNode(id: "back", common: PenNodeCommon(), kind: .ref(PenNode.RefData(ref: "compB"))),
            parentID: "compA", pageID: nil
        )))
        try more(ours)
        let theirs = EditableDocument(from: base.materialize())
        try edit(theirs)
        let (merged, result) = Fixture.merge(base, ours, theirs)
        #expect(merged.componentLoops.isEmpty)
        return (merged, result)
    }

    private static func set(_ nodeID: String, _ properties: [String: AnyCodable]) -> EditOperation {
        .setProperties(EditOperation.SetProperties(nodeID: nodeID, properties: properties))
    }

    private static func refData(_ nodeID: String, in document: EditableDocument) throws -> PenNode.RefData {
        guard case let .ref(data)? = document.nodes[nodeID]?.kind else {
            throw EditingError.notARefNode(id: nodeID)
        }
        return data
    }

    @Test("A left-out retarget keeps the file's other change to a node ours also changed")
    func retargetOfANodeBothChanged() throws {
        let (merged, result) = try Self.merge(
            theirs: { try $0.apply(Self.set("inst", ["kind.ref": "compA", "common.x": 7])) },
            ours: { try $0.apply(Self.set("inst", ["common.name": "mine"])) }
        )
        #expect(result.conflicts.map(\.subject) == [.property(nodeID: "inst", path: "kind.ref")])
        #expect(result.conflicts.map(\.kind) == [.wouldCloseComponentLoop])
        #expect(try Self.refData("inst", in: merged).ref == "compC")
        #expect(merged.nodes["inst"]?.common.name == "mine")
        #expect(merged.nodes["inst"]?.common.x == .literal(7))
    }

    @Test("A left-out retarget takes the overrides written for the new target with it, each reported")
    func retargetWithOverrides() throws {
        let (merged, result) = try Self.merge(theirs: { theirs in
            try theirs.apply(Self.set("inst", ["kind.ref": "compA", "common.name": "theirs"]))
            try theirs.apply(.overrideRoot(EditOperation.OverrideRoot(refNodeID: "inst", properties: ["fill": "#112233"])))
        })
        #expect(Set(result.conflicts.map(\.subject)) == [
            .property(nodeID: "inst", path: "kind.ref"), .property(nodeID: "inst", path: "kind.rootOverrides"),
        ])
        #expect(try Self.refData("inst", in: merged) == PenNode.RefData(ref: "compC"))
        #expect(merged.nodes["inst"]?.common.name == "theirs")
    }

    @Test("A left-out slot fill keeps the file's other keys of the same override")
    func overrideKeyBesideTheLoopingOne() throws {
        let fill: AnyCodable = .array([.dictionary(["type": .string("ref"), "id": .string("fill1"), "ref": .string("compA")])])
        let (merged, result) = try Self.merge(theirs: { theirs in
            try theirs.apply(.overrideDescendant(EditOperation.OverrideDescendant(
                refNodeID: "inst", descendantID: "slot", properties: ["children": fill, "opacity": 0.5]
            )))
            try theirs.apply(.overrideDescendant(EditOperation.OverrideDescendant(
                refNodeID: "inst", descendantID: "one", properties: ["opacity": 0.25]
            )))
        })
        #expect(result.conflicts.map(\.subject) == [.descendantOverride(nodeID: "inst", descendant: "slot", key: "children")])
        #expect(result.conflicts.first?.theirs == fill)
        let overrides = try #require(try Self.refData("inst", in: merged).descendants)
        #expect(overrides["slot"]?.properties == ["opacity": 0.5])
        #expect(overrides["one"]?.properties == ["opacity": 0.25])
    }

    @Test("A left-out replacement keeps the file's other overrides")
    func replacementBesideOtherOverrides() throws {
        let replacement: [String: AnyCodable] = ["type": .string("ref"), "id": .string("swap1"), "ref": .string("compA")]
        let (merged, result) = try Self.merge(theirs: { theirs in
            try theirs.apply(.overrideDescendant(EditOperation.OverrideDescendant(
                refNodeID: "inst", descendantID: "one", properties: replacement
            )))
            try theirs.apply(.overrideDescendant(EditOperation.OverrideDescendant(
                refNodeID: "inst", descendantID: "slot", properties: ["opacity": 0.25]
            )))
        })
        #expect(result.conflicts.map(\.subject) == [.descendantOverride(nodeID: "inst", descendant: "one", key: nil)])
        let overrides = try #require(try Self.refData("inst", in: merged).descendants)
        #expect(overrides["one"] == nil)
        #expect(overrides["slot"]?.properties == ["opacity": 0.25])
    }

    @Test("A left-out root override keeps the file's other root overrides")
    func rootOverrideBesideTheLoopingOne() throws {
        let fill: AnyCodable = .array([.dictionary(["type": .string("ref"), "id": .string("fill1"), "ref": .string("compA")])])
        let (merged, result) = try Self.merge(theirs: { theirs in
            try theirs.apply(.overrideRoot(EditOperation.OverrideRoot(
                refNodeID: "inst", properties: ["children": fill, "fill": "#112233"]
            )))
        })
        #expect(result.conflicts.map(\.subject) == [.rootOverride(nodeID: "inst", key: "children")])
        #expect(try Self.refData("inst", in: merged).rootOverrides == ["fill": "#112233"])
    }

    @Test("A left-out retype keeps the file's changes to what every type holds")
    func retypeKeepsCommonProperties() throws {
        let (merged, result) = try Self.merge(theirs: { theirs in
            try theirs.apply(.deleteNode(EditOperation.DeleteNode(nodeID: "text")))
            try theirs.apply(.updateKind(EditOperation.UpdateKind(nodeID: "box", kind: .ref(PenNode.RefData(ref: "compA")))))
            try theirs.apply(Self.set("box", ["common.name": "theirs"]))
        })
        #expect(result.conflicts.map(\.subject) == [.property(nodeID: "box", path: "type")])
        #expect(merged.nodes["box"]?.kind.typeName == "frame")
        #expect(merged.nodes["box"]?.common.name == "theirs")
        #expect(merged.children["box"] == [])
    }

    @Test("A left-out reusable flag keeps the file's other changes to the node")
    func reusableKeepsOtherProperties() throws {
        let base = try Self.base()
        let ours = EditableDocument(from: base.materialize())
        try ours.apply(.insertNode(EditOperation.InsertNode(
            node: PenNode(id: "back", common: PenNodeCommon(), kind: .ref(PenNode.RefData(ref: "compB"))),
            parentID: "holder", pageID: nil
        )))
        let theirs = EditableDocument(from: base.materialize())
        try theirs.apply(Self.set("holder", ["common.reusable": true, "common.name": "theirs"]))
        try theirs.apply(.insertNode(EditOperation.InsertNode(
            node: PenNode(id: "uses", common: PenNodeCommon(), kind: .ref(PenNode.RefData(ref: "holder"))),
            parentID: "compB", pageID: nil
        )))

        let (merged, result) = Fixture.merge(base, ours, theirs)

        #expect(merged.componentLoops.isEmpty)
        #expect(result.conflicts.map(\.subject) == [.property(nodeID: "holder", path: "common.reusable")])
        #expect(merged.nodes["holder"]?.common.reusable != true)
        #expect(merged.nodes["holder"]?.common.name == "theirs")
    }

    @Test("A left-out inserted component gives back the nodes the file had moved into it")
    func leftOutInsertKeepsMovedNodes() throws {
        let (merged, result) = try Self.merge(theirs: { theirs in
            try theirs.apply(.insertNode(EditOperation.InsertNode(
                node: PenNode(id: "wrap", common: PenNodeCommon(reusable: true), kind: .frame(PenNode.FrameData(children: [
                    PenNode(id: "uses", common: PenNodeCommon(), kind: .ref(PenNode.RefData(ref: "compA"))),
                ]))),
                parentID: nil, pageID: nil
            )))
            try theirs.apply(.insertNode(EditOperation.InsertNode(
                node: PenNode(id: "link", common: PenNodeCommon(), kind: .ref(PenNode.RefData(ref: "wrap"))),
                parentID: "compB", pageID: nil
            )))
            try theirs.apply(.moveNode(EditOperation.MoveNode(nodeID: "box", newParentID: "wrap", pageID: nil)))
        })

        #expect(Set(result.conflicts.map(\.subject)) == [.existence(nodeID: "wrap"), .parent(nodeID: "box")])
        #expect(merged.nodes["wrap"] == nil)
        #expect(merged.parents["box"] == "compB")
        #expect(merged.children["box"] == ["text"])
    }

    @Test("A left-out retarget reports the variant the file chose for the new target")
    func retargetWithVariant() throws {
        let (merged, result) = try Self.merge(theirs: { theirs in
            // A file may hold a variant on a plain component, which no author may write.
            try theirs.replayingSettledState {
                try theirs.apply(Self.set("inst", ["kind.ref": "compA", "kind.variant": ["size": "small"]]))
            }
        })

        #expect(Set(result.conflicts.map(\.subject)) == [
            .property(nodeID: "inst", path: "kind.ref"), .property(nodeID: "inst", path: "kind.variant"),
        ])
        #expect(try Self.refData("inst", in: merged) == PenNode.RefData(ref: "compC"))
    }

    @Test("A left-out inserted component gives back a parent and child the file moved into it one by one")
    func leftOutInsertKeepsParentAndChild() throws {
        let (merged, _) = try Self.merge(theirs: { theirs in
            try theirs.apply(.insertNode(EditOperation.InsertNode(
                node: PenNode(id: "wrap", common: PenNodeCommon(reusable: true), kind: .frame(PenNode.FrameData(children: [
                    PenNode(id: "uses", common: PenNodeCommon(), kind: .ref(PenNode.RefData(ref: "compA"))),
                ]))),
                parentID: nil, pageID: nil
            )))
            try theirs.apply(.insertNode(EditOperation.InsertNode(
                node: PenNode(id: "link", common: PenNodeCommon(), kind: .ref(PenNode.RefData(ref: "wrap"))),
                parentID: "compB", pageID: nil
            )))
            // The child leaves first, so it sits ahead of its old parent inside `wrap`.
            for id in ["text", "box"] {
                try theirs.apply(.moveNode(EditOperation.MoveNode(nodeID: id, newParentID: "wrap", pageID: nil)))
            }
        })

        #expect(merged.parents["box"] == "compB")
        #expect(merged.parents["text"] == "box")
    }
}
