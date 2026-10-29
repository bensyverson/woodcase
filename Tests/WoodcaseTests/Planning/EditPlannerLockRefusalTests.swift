//
//  EditPlannerLockRefusalTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A locked node refuses every planned write to itself and everything inside it, but its
/// lock (Ben's ruling of 2026-10-28, leaf `jN9tjN`): the refusal names the unlock to make,
/// and unlocking is always planned.
@MainActor
struct EditPlannerLockRefusalTests {
    private static let locked = PenMetadata.WoodcaseKey.locked.propertyPath

    // MARK: - Property writes

    @Test("A set on a locked node is refused, naming the unlock")
    func setOnLockedNode() throws {
        let document = try LockFixture.document()
        let refusal = try #require(LockFixture.refusal(.set(["common.opacity": 0.5]), at: "Board/Card", in: document))
        #expect(refusal.code == .nodeLocked)
        #expect(refusal.suggestion == "\(Self.locked)=false")
        #expect(refusal.detail == .nodeLocked(nodeID: "Crd01", lockedNodeID: "Crd01", relation: .isLocked))
        #expect(refusal.message.contains("Board/Card"))
        #expect(refusal.message.contains(#""common.locked":false"#))
    }

    @Test("A set on a node inside a locked one is refused, naming the node that holds the lock")
    func setInsideLockedNode() throws {
        let document = try LockFixture.document()
        let refusal = try #require(LockFixture.refusal(.set(["kind.width": 80]), at: "Board/Card/Title", in: document))
        #expect(refusal.code == .nodeLocked)
        #expect(refusal.detail == .nodeLocked(nodeID: "Ttl01", lockedNodeID: "Crd01", relation: .insideLocked))
    }

    @Test("A bind on a locked node is refused")
    func bindOnLockedNode() throws {
        let document = try LockFixture.document()
        let bind = LockFixture.refusal(.bind(property: "common.opacity", variable: "half"), at: "Board/Card", in: document)
        #expect(bind?.code == .nodeLocked)
    }

    @Test("An override on a locked instance is refused")
    func overrideOnLockedInstance() throws {
        let document = try LockFixture.document()
        let refusal = try #require(LockFixture.refusal(.override(["fill": "#FF0000"]), at: "Board/Badge/Dot", in: document))
        #expect(refusal.code == .nodeLocked)
        #expect(refusal.detail == .nodeLocked(nodeID: "Bdg01", lockedNodeID: "Bdg01", relation: .isLocked))
        // The component is not locked: another instance of it takes the same override.
        #expect(LockFixture.refusal(.override(["fill": "#FF0000"]), at: "Board/Chip/Dot", in: document) == nil)
    }

    @Test("A routed gesture write on a locked node is refused")
    func routedWriteOnLockedNode() throws {
        let document = try LockFixture.document()
        let target = try document.resolve(#require(NodeAddress("Board/Card/Title")))
        let refusal = LockFixture.refusal { () throws(EditRefusal) in
            _ = try EditPlanner.routeWrites(["common.x": 20], at: target, in: document)
        }
        #expect(refusal?.code == .nodeLocked)
    }

    @Test("An inspector's routed intent on a locked node is refused")
    func routedIntentOnLockedNode() throws {
        let document = try LockFixture.document()
        let target = try document.resolve(#require(NodeAddress("Board/Card")))
        let refusal = LockFixture.refusal { () throws(EditRefusal) in
            _ = try EditPlanner.plan(.set(["common.opacity": 0.5]), routedAt: target, in: document)
        }
        #expect(refusal?.code == .nodeLocked)
    }

    // MARK: - The lock itself

    @Test("Unlocking a locked node always plans")
    func unlockingPlans() throws {
        let document = try LockFixture.document()
        #expect(LockFixture.refusal(.set(["common.opacity": 0.5]), at: "Board/Card", in: document)?.code == .nodeLocked)
        let plan = try EditPlanner.plan(.set([Self.locked: false]), at: #require(NodeAddress("Board/Card")), in: document)
        try WrapFixture.apply(plan.operations, to: document)
        #expect(document.node(id: "Crd01")?.isLocked == false)
        #expect(LockFixture.refusal(.set(["common.opacity": 0.5]), at: "Board/Card", in: document) == nil)
    }

    @Test("An inspector unlocks through the routed planner too")
    func routedUnlockPlans() throws {
        let document = try LockFixture.document()
        let target = try document.resolve(#require(NodeAddress("Board/Card")))
        #expect(LockFixture.refusal { () throws(EditRefusal) in
            _ = try EditPlanner.plan(.set(["common.opacity": 0.5]), routedAt: target, in: document)
        }?.code == .nodeLocked)
        let plan = try EditPlanner.plan(.set([Self.locked: false]), routedAt: target, in: document)
        try WrapFixture.apply(plan.operations, to: document)
        #expect(document.node(id: "Crd01")?.isLocked == false)
    }

    @Test("Locking a node already locked, or one inside a locked node, plans")
    func lockingPlans() throws {
        let document = try LockFixture.document()
        #expect(LockFixture.refusal(.set([Self.locked: true]), at: "Board/Card", in: document) == nil)
        #expect(LockFixture.refusal(.set([Self.locked: true]), at: "Board/Card/Title", in: document) == nil)
        // Locking a node inside a locked one does not make it writable.
        #expect(LockFixture.refusal(.set(["kind.width": 80]), at: "Board/Card/Title", in: document)?.code == .nodeLocked)
    }

    @Test("The lock-exempt properties are the lock, the default text style mark, visibility and the name, by their paths")
    func exemptProperties() {
        #expect(LockExemptProperty.allCases.map(\.propertyPath) == [Self.locked, "kind.defaultTextStyle", "common.enabled", "common.name"])
    }

    @Test("Renaming a locked node, or one inside it, plans: the name is lock-exempt (Ben, 2026-10-29)")
    func renameIsExempt() throws {
        let document = try LockFixture.document()
        let plan = try EditPlanner.plan(.set(["common.name": "Hero"]), at: #require(NodeAddress("Board/Card")), in: document)
        try WrapFixture.apply(plan.operations, to: document)
        #expect(document.node(id: "Crd01")?.common.name == "Hero")
        #expect(LockFixture.refusal(.set(["common.name": "Heading"]), at: "Board/Hero/Title", in: document) == nil)
        // A rename with anything else in the same write is still refused.
        #expect(LockFixture.refusal(.set(["common.name": "Card", "common.opacity": 0.5]), at: "Board/Hero", in: document)?.code == .nodeLocked)
    }

    @Test("Hiding or showing a locked node, or one inside it, plans: visibility is lock-exempt (Ben, 2026-10-29)")
    func visibilityIsExempt() throws {
        let document = try LockFixture.document()
        let plan = try EditPlanner.plan(.set(["common.enabled": false]), at: #require(NodeAddress("Board/Card")), in: document)
        try WrapFixture.apply(plan.operations, to: document)
        #expect(document.node(id: "Crd01")?.common.enabled == .literal(false))
        #expect(LockFixture.refusal(.set(["common.enabled": true]), at: "Board/Card", in: document) == nil)
        #expect(LockFixture.refusal(.set(["common.enabled": false]), at: "Board/Card/Title", in: document) == nil)
        // Visibility with anything else in the same write is still refused.
        #expect(LockFixture.refusal(.set(["common.enabled": true, "common.opacity": 0.5]), at: "Board/Card", in: document)?.code == .nodeLocked)
    }

    @Test("Unlocking with another property in the same write is refused")
    func unlockWithAnotherWriteIsRefused() throws {
        let document = try LockFixture.document()
        let refusal = LockFixture.refusal(.set([Self.locked: false, "common.opacity": 0.5]), at: "Board/Card", in: document)
        #expect(refusal?.code == .nodeLocked)
    }

    @Test("Writing back the value a locked node already holds plans, as it changes nothing")
    func sameValuePlans() throws {
        let document = try LockFixture.document()
        #expect(LockFixture.refusal(.set(["kind.width": 200]), at: "Board/Card", in: document) == nil)
        #expect(LockFixture.refusal(.set(["kind.width": 201]), at: "Board/Card", in: document)?.code == .nodeLocked)
    }

    // MARK: - Structure

    @Test("Deleting a locked node, or a node inside one, is refused")
    func deleteLocked() throws {
        let document = try LockFixture.document()
        for id in ["Crd01", "Ttl01"] {
            let refusal = LockFixture.refusal { () throws(EditRefusal) in
                _ = try EditPlanner.planDelete(nodeIDs: [id], in: document)
            }
            #expect(refusal?.code == .nodeLocked, "\(id)")
        }
        // An unlocked node beside the locked one deletes as it always has.
        #expect(LockFixture.refusal { () throws(EditRefusal) in
            _ = try EditPlanner.planDelete(nodeIDs: ["Lse01"], in: document)
        } == nil)
    }

    @Test("Deleting a node that holds a locked one is refused, naming the locked node")
    func deleteAncestorOfLocked() throws {
        let document = try LockFixture.document()
        let refusal = LockFixture.refusal { () throws(EditRefusal) in
            _ = try EditPlanner.planDelete(nodeIDs: ["Brd01"], in: document)
        }
        #expect(refusal?.code == .nodeLocked)
        #expect(refusal?.detail == .nodeLocked(nodeID: "Brd01", lockedNodeID: "Crd01", relation: .holdsLocked))
    }

    @Test("Moving a locked node, out of one, or into one is refused")
    func moveLocked() throws {
        let document = try LockFixture.document()
        let layout = WrapFixture.layout(of: document)
        let moves: [(String, String?)] = [("Crd01", nil), ("Ttl01", "Brd01"), ("Lse01", "Crd01")]
        for (id, parent) in moves {
            let refusal = LockFixture.refusal { () throws(EditRefusal) in
                _ = try EditPlanner.planMove(nodeID: id, into: parent, in: document, layout: layout)
            }
            #expect(refusal?.code == .nodeLocked, "\(id) into \(parent ?? "the root")")
        }
        let run = LockFixture.refusal { () throws(EditRefusal) in
            _ = try EditPlanner.planMove(nodeIDs: ["Lse01"], into: "Crd01", in: document, layout: layout)
        }
        #expect(run?.code == .nodeLocked)
        // Moving the node that holds a locked one plans: the locked node's own storage,
        // and its place in its parent, are untouched (as Figma moves a locked layer's parent).
        #expect(LockFixture.refusal { () throws(EditRefusal) in
            _ = try EditPlanner.planMove(nodeID: "Brd01", into: nil, at: 2, in: document, layout: layout)
        } == nil)
    }

    @Test("Grouping a locked node, or ungrouping one, is refused")
    func groupAndUngroup() throws {
        let document = try LockFixture.document()
        let layout = WrapFixture.layout(of: document)
        let group = LockFixture.refusal { () throws(EditRefusal) in
            _ = try EditPlanner.planGroup(nodeIDs: ["Crd01", "Lse01"], kind: .group, in: document, layout: layout)
        }
        #expect(group?.code == .nodeLocked)
        let ungroup = LockFixture.refusal { () throws(EditRefusal) in
            _ = try EditPlanner.planUngroup(groupID: "Crd01", in: document, layout: layout)
        }
        #expect(ungroup?.code == .nodeLocked)
    }

    @Test("Scaling a node that holds a locked one is refused: the scale writes the locked node")
    func scaleAncestorOfLocked() throws {
        let document = try LockFixture.document()
        let layout = WrapFixture.layout(of: document)
        let refusal = LockFixture.refusal { () throws(EditRefusal) in
            _ = try EditPlanner.planScale(nodeIDs: ["Brd01"], by: 2, anchor: .topLeft, in: document, layout: layout)
        }
        #expect(refusal?.code == .nodeLocked)
    }

    @Test("Duplicating a locked node beside it plans, and the copy keeps the lock and refuses writes")
    func duplicateLocked() throws {
        let document = try LockFixture.document()
        let plan = try EditPlanner.planDuplicate(nodeIDs: ["Crd01"], in: document)
        try WrapFixture.apply(plan.operations, to: document)
        let copies = document.childIDs(of: "Brd01").filter { !["Crd01", "Lse01", "Bdg01", "Chi01"].contains($0) }
        #expect(copies.count == 1)
        let copy = try #require(copies.first)
        #expect(document.node(id: copy)?.isLocked == true)
        #expect(LockFixture.refusal(.set(["common.opacity": 0.5]), at: "#\(copy)", in: document)?.code == .nodeLocked)
    }
}
