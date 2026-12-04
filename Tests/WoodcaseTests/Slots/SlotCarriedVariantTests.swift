//
//  SlotCarriedVariantTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Slot edits that move content a file already holds (leaf crU09d) judge it as carried: a
/// stale `variant` inside the content passes, as it does in a paste, while a value the
/// writer newly types is still refused.
@MainActor
struct SlotCarriedVariantTests {
    private static let json = #"""
    {"version":"2.26","children":[
      {"type":"variants","id":"set01","name":"Btn","reusable":{"size":["small","large"]},"children":[
        {"type":"frame","id":"vSmal","name":"S","reusable":{"size":"small"},"width":10,"height":10},
        {"type":"frame","id":"vLarg","name":"L","reusable":{"size":"large"},"width":20,"height":20}]},
      {"type":"frame","id":"Card1","name":"Card","reusable":true,"layout":"vertical","children":[
        {"type":"frame","id":"Body1","name":"Body","slot":["set01"],"layout":"vertical","width":50,"height":50}]},
      {"type":"frame","id":"Card2","name":"Card Two","reusable":true,"layout":"vertical","children":[
        {"type":"frame","id":"Body2","name":"Body","slot":["set01"],"layout":"vertical","width":50,"height":50}]},
      {"type":"frame","id":"Wrap1","name":"Wrap","reusable":true,"layout":"vertical","children":[
        {"type":"ref","id":"WStal","name":"WS","ref":"set01","variant":{"size":"gone"}}]},
      {"id":"Src","type":"ref","ref":"Card1","x":300,"y":0,"descendants":{"Body1":{"children":[
        {"type":"ref","id":"Stale","name":"S","ref":"set01","variant":{"size":"gone"}},
        {"type":"ref","id":"Fine1","name":"F","ref":"set01","variant":{"size":"large"}},
        {"type":"ref","id":"Fine2","name":"F2","ref":"set01","variant":{"size":"small"}},
        {"type":"ref","id":"InWrap","name":"IW","ref":"Wrap1"}]}}},
      {"id":"Lone","type":"ref","ref":"Card1","x":900,"y":0,"descendants":{"Body1":{"children":[
        {"type":"ref","id":"LWrap","name":"LW","ref":"Wrap1"}]}}},
      {"id":"Dst","type":"ref","ref":"Card1","x":600,"y":0,"descendants":{"Body1":{"children":[
        {"type":"ref","id":"DFine","name":"D","ref":"set01","variant":{"size":"small"}}]}}}
    ]}
    """#

    private func document() throws -> EditableDocument {
        try EditableDocument(from: PenParser.parse(Data(Self.json.utf8)))
    }

    private func layout(_ doc: EditableDocument) -> PenLayoutState {
        SlotScreenFixture.layout(of: doc)
    }

    /// Whether an instance's `Body1` fill holds the stale node, anywhere inside it.
    private func staleHeld(by refID: String, in doc: EditableDocument) -> Bool {
        guard case let .array(children)? = SlotScreenFixture.entry("Body1", of: refID, in: doc)?["children"] else { return false }
        return SlotJSON.node("Stale", in: children) != nil
    }

    @Test("Moving stale slot content into another instance's slot is not refused", arguments: [false, true])
    func moveIntoAnotherSlot(collaborative: Bool) throws {
        let doc = try document()
        if collaborative {
            try doc.makeCollaborative(peerID: PeerID(rawValue: "aaa"))
        }
        let plan = try EditPlanner.planMove(
            nodeIDs: ["Src/Stale"], into: "Dst/Body1", at: nil, keepingDrawnPlace: nil, in: doc, layout: layout(doc)
        )
        for operation in plan.operations {
            _ = try doc.applyLocal(operation)
        }
        #expect(staleHeld(by: "Dst", in: doc))
        #expect(!staleHeld(by: "Src", in: doc))
    }

    @Test("Moving stale slot content onto the canvas is not refused", arguments: [false, true])
    func moveToCanvas(collaborative: Bool) throws {
        let doc = try document()
        if collaborative {
            try doc.makeCollaborative(peerID: PeerID(rawValue: "aaa"))
        }
        let plan = try EditPlanner.planMove(
            nodeIDs: ["Src/Stale"], into: nil, at: nil, keepingDrawnPlace: nil, in: doc, layout: layout(doc)
        )
        for operation in plan.operations {
            _ = try doc.applyLocal(operation)
        }
        #expect(!staleHeld(by: "Src", in: doc))
    }

    @Test("Deleting a sibling of stale slot content, and grouping and ungrouping it, are not refused")
    func inPlaceRewrites() throws {
        let doc = try document()
        let delete = try EditPlanner.planDelete(nodeIDs: ["Src/Fine1"], in: doc)
        try SlotScreenFixture.apply(delete.operations, to: doc)
        #expect(staleHeld(by: "Src", in: doc))

        let group = try EditPlanner.planGroup(
            nodeIDs: ["Src/Stale", "Src/Fine2"], kind: .frame, in: doc, layout: layout(doc)
        )
        try SlotScreenFixture.apply(group.operations, to: doc)
        let ungroup = try EditPlanner.planUngroup(groupIDs: [group.wrapperID], in: doc, layout: layout(doc))
        try SlotScreenFixture.apply(ungroup.operations, to: doc)
        #expect(staleHeld(by: "Src", in: doc))
    }

    @Test("Moving a group holding stale content into another slot is not refused")
    func moveGroupIntoAnotherSlot() throws {
        let doc = try document()
        let group = try EditPlanner.planGroup(
            nodeIDs: ["Src/Stale", "Src/Fine2"], kind: .frame, in: doc, layout: layout(doc)
        )
        try SlotScreenFixture.apply(group.operations, to: doc)
        let plan = try EditPlanner.planMove(
            nodeIDs: [group.wrapperID], into: "Dst/Body1", at: nil, keepingDrawnPlace: nil, in: doc, layout: layout(doc)
        )
        try SlotScreenFixture.apply(plan.operations, to: doc)
        #expect(!staleHeld(by: "Src", in: doc))
    }

    @Test("Swapping an instance whose fill holds stale content keeps the fill")
    func swap() throws {
        let doc = try document()
        let plan = try EditPlanner.planSwap(instanceID: "Src", to: "Card2", in: doc)
        try SlotScreenFixture.apply(plan.operations, to: doc)
        guard case let .array(children)? = SlotScreenFixture.entry("Body2", of: "Src", in: doc)?["children"] else {
            Issue.record("the fill did not follow the slot")
            return
        }
        #expect(SlotJSON.node("Stale", in: children) != nil)
    }

    @Test("Detaching a component used as a fill copies the stale variant its content holds", arguments: [false, true])
    func detachFillInstance(collaborative: Bool) throws {
        let doc = try document()
        if collaborative {
            try doc.makeCollaborative(peerID: PeerID(rawValue: "aaa"))
        }
        let plan = try EditPlanner.planDelete(nodeIDs: ["Wrap1"], components: .detach, in: doc, layout: layout(doc))
        for operation in plan.operations {
            _ = try doc.applyLocal(operation)
        }
        #expect(doc.node(id: "Wrap1") == nil)
        guard case let .array(children)? = SlotScreenFixture.entry("Body1", of: "Lone", in: doc)?["children"],
              case let .dictionary(frame)? = children.first, case let .array(inner)? = frame["children"]
        else {
            Issue.record("the fill was not detached into a frame")
            return
        }
        #expect(inner.count == 1)
    }

    @Test("A node the writer newly types is still refused")
    func typedIsRefused() throws {
        let doc = try document()
        let typed = EditOperation.overrideDescendant(EditOperation.OverrideDescendant(
            refNodeID: "Dst", descendantID: "Body1",
            properties: ["children": .array([.dictionary([
                "type": .string("ref"), "id": .string("New1"), "ref": .string("set01"),
                "variant": .dictionary(["size": .string("gone")]),
            ])])]
        ))
        #expect(throws: EditingError.self) { try doc.apply(typed) }
    }
}
