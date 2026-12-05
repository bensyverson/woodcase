//
//  ComponentDeletePlanTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Deleting a page or a board whose components are used elsewhere: refuse, detach the
/// instances, or move the components to the first page.
@MainActor
struct ComponentDeletePlanTests {
    private let document: EditableDocument

    init() throws {
        document = try PageVerbFixture.document()
    }

    private func deletePage(_ id: String, _ components: ComponentDisposition) throws -> DeletionPlan {
        let plan = try EditPlanner.planDeletePage(
            id, components: components, in: document, layout: PageVerbFixture.layout(document)
        )
        try PageVerbFixture.apply(plan.operations, to: document)
        return plan
    }

    private func deleteNodes(_ ids: [String], _ components: ComponentDisposition) throws -> DeletionPlan {
        let plan = try EditPlanner.planDelete(
            nodeIDs: ids, components: components, in: document, layout: PageVerbFixture.layout(document)
        )
        try PageVerbFixture.apply(plan.operations, to: document)
        return plan
    }

    private func isInstance(_ id: String) -> Bool {
        guard case .ref = document.node(id: id)?.kind else { return false }
        return true
    }

    /// What stands on the first page, each by name and node type: a detached instance's
    /// copy takes a new id, so it is found by where it stands.
    private func pageOneRoots() -> [String] {
        document.rootIDs(onPage: "pgOne").compactMap { id in
            document.node(id: id).map { "\($0.common.name ?? id) \($0.kind.typeName)" }
        }
    }

    @Test("An editor can ask what deleting some boards would strand")
    func stranded() {
        #expect(Set(document.strandedInstances(deleting: ["lib01"])) == ["ins02"])
        #expect(Set(document.strandedInstances(deleting: ["lib01", "cmp01"])) == ["ins01", "ins02"])
        #expect(document.strandedInstances(deleting: ["brd01"]).isEmpty)
    }

    @Test("Refusing is the default: a page whose components are used elsewhere is kept")
    func refusePage() {
        expectRefusal("componentHasInstances") { try deletePage("pgTwo", .refuse) }
        #expect(document.pages.count == 2)
    }

    @Test("Detaching a page delete turns the instances elsewhere into copies")
    func detachPage() throws {
        let plan = try deletePage("pgTwo", .detach)
        #expect(document.pages.map(\.id) == ["pgOne"])
        #expect(Set(plan.detachedInstanceIDs) == ["ins01", "ins02"])
        #expect(pageOneRoots() == ["Board frame", "Go frame", "Tag frame"])
    }

    @Test("Moving components keeps those used elsewhere, and what they use, on the first page left")
    func moveFromPage() throws {
        let plan = try deletePage("pgTwo", .move)
        #expect(document.pages.map(\.id) == ["pgOne"])
        #expect(Set(plan.movedComponentIDs) == ["cmp01", "chp01", "dot01"])
        for id in ["cmp01", "chp01", "dot01"] {
            #expect(document.parentID(of: id) == nil)
            #expect(document.pageID(containing: id) == "pgOne")
        }
        #expect(document.node(id: "loc01") == nil)
        #expect(document.node(id: "lib01") == nil)
        #expect(isInstance("ins01") && isInstance("ins02") && isInstance("dts01"))
        #expect(RootOverlap.overlaps(in: document).isEmpty)
    }

    @Test("Deleting the first page moves its used components to the page that becomes first")
    func moveFromFirstPage() throws {
        let used = try PageAddressFixture.document(pages: #"""
        {"type":"page","id":"pgOne","name":"Home","children":[
         {"type":"frame","id":"cmp01","name":"Button","reusable":true,"x":0,"y":0,"width":80,"height":40}]},
        {"type":"page","id":"pgTwo","name":"Parts","children":[
         {"type":"ref","id":"ins01","name":"Go","ref":"cmp01","x":0,"y":0}]}
        """#)
        let plan = try EditPlanner.planDeletePage("pgOne", components: .move, in: used, layout: PageVerbFixture.layout(used))
        try PageVerbFixture.apply(plan.operations, to: used)
        #expect(used.pages.map(\.id) == ["pgTwo"])
        #expect(used.pageID(containing: "cmp01") == "pgTwo")
        #expect(RootOverlap.overlaps(in: used).isEmpty)
    }

    @Test("The only page, and a page holding a locked node, are refused")
    func pageRefusals() throws {
        let one = try PageAddressFixture.singlePage()
        expectRefusal("lastPage") {
            try EditPlanner.planDeletePage("page", components: .refuse, in: one, layout: PageVerbFixture.layout(one))
        }
        try document.apply(.setProperties(EditOperation.SetProperties(
            nodeID: "loc01", properties: [PenMetadata.WoodcaseKey.locked.propertyPath: true]
        )))
        expectRefusal("nodeLocked") { try deletePage("pgTwo", .detach) }
    }

    @Test("A detach that would rewrite a locked instance elsewhere is refused")
    func lockedInstance() throws {
        try document.apply(.setProperties(EditOperation.SetProperties(
            nodeID: "ins02", properties: [PenMetadata.WoodcaseKey.locked.propertyPath: true]
        )))
        expectRefusal("nodeLocked") { try deletePage("pgTwo", .detach) }
        expectRefusal("nodeLocked") { try deleteNodes(["lib01"], .detach) }
    }

    @Test("A board delete refuses by default, and detaches the instances of what it holds")
    func detachBoard() throws {
        expectRefusal("componentHasInstances") { try deleteNodes(["lib01"], .refuse) }
        let plan = try deleteNodes(["lib01"], .detach)
        #expect(document.node(id: "lib01") == nil)
        #expect(pageOneRoots() == ["Board frame", "Go ref", "Tag frame"])
        #expect(plan.detachedInstanceIDs == ["ins02"])
    }

    @Test("A board delete moves the components it holds that are used elsewhere to the first page")
    func moveFromBoard() throws {
        let plan = try deleteNodes(["lib01"], .move)
        #expect(document.node(id: "lib01") == nil)
        #expect(Set(plan.movedComponentIDs) == ["chp01", "dot01"])
        #expect(document.pageID(containing: "chp01") == "pgOne")
        #expect(isInstance("ins02"))
        #expect(RootOverlap.overlaps(in: document).isEmpty)
    }

    @Test("A board that is itself the used component moves to the first page and nothing is deleted")
    func moveTheBoardItself() throws {
        let plan = try deleteNodes(["cmp01"], .move)
        #expect(plan.movedComponentIDs == ["cmp01"])
        #expect(document.pageID(containing: "cmp01") == "pgOne")
        #expect(isInstance("ins01"))
    }

    @Test("Moving cannot delete a used component already on the first page's canvas")
    func staysPut() throws {
        _ = try deleteNodes(["cmp01"], .move)
        expectRefusal("componentStaysPut") { try deleteNodes(["cmp01"], .move) }
        #expect(document.node(id: "cmp01") != nil)
    }

    @Test("With nothing used elsewhere, either choice is the plain delete")
    func nothingStranded() throws {
        let plan = try deleteNodes(["brd01"], .move)
        #expect(plan.movedComponentIDs.isEmpty)
        #expect(document.node(id: "brd01") == nil)
    }

    @Test("A page delete takes the connectors elsewhere that end on what it removes")
    func connectors() throws {
        try document.apply(.insertNode(EditOperation.InsertNode(
            node: PenNode(id: "con01", common: PenNodeCommon(name: "Wire"), kind: .connection(PenNode.ConnectionData(
                source: PenNode.ConnectionData.Endpoint(path: "brd01", anchor: .right),
                target: PenNode.ConnectionData.Endpoint(path: "loc01", anchor: .left)
            ))),
            pageID: "pgOne"
        )))
        let plan = try deletePage("pgTwo", .move)
        #expect(plan.connectorIDs == ["con01"])
        #expect(document.node(id: "con01") == nil)
    }
}
