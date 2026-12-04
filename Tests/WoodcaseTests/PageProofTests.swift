//
//  PageProofTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// The multi-page safety proof, store part: each operation changes exactly the parts it
/// names, every other page, node and document member encodes byte-identically, and its
/// undo, redo and logged inverse give the original bytes back.
@MainActor
struct PageProofTests {
    struct Case: Sendable, CustomTestStringConvertible {
        let testDescription: String
        let operation: EditOperation
        /// The units of ``PageProofFixture/units(_:)`` the operation names.
        let changed: Set<String>
        /// Whether the operation detaches an instance, whose copy takes new ids.
        var detaches = false
    }

    /// A page's whole bytes and its top-level list.
    private nonisolated static func page(_ id: String) -> Set<String> {
        ["page.\(id)", "page.\(id).roots"]
    }

    /// Every unit of a page that arrives or leaves, with its nodes.
    private nonisolated static func wholePage(_ id: String, nodes: [String]) -> Set<String> {
        page(id).union(["pages", "page.\(id).header"]).union(nodes.map { "node.\($0)" })
    }

    private nonisolated static func rectangle(_ id: String) -> PenNode {
        PenNode(id: id, common: PenNodeCommon(), kind: .rectangle(PenNode.RectangleData()))
    }

    private nonisolated static let color = PenVariable(type: .color, value: .simple(.string("#00ff00")))

    nonisolated static let cases: [Case] = pageCases + structureCases + nodeCases + documentCases

    private nonisolated static let pageCases: [Case] = [
        Case(
            testDescription: "insert a page",
            operation: .insertPage(EditOperation.InsertPage(page: PenPage(id: "pgNew", name: "New", children: [rectangle("new01")]), index: 1)),
            changed: wholePage("pgNew", nodes: ["new01"])
        ),
        Case(
            testDescription: "delete a page",
            operation: .deletePage(EditOperation.DeletePage(pageID: "pgSix")),
            changed: wholePage("pgSix", nodes: ["frm01", "empt1", "dsh01"])
        ),
        Case(
            testDescription: "delete a page, detaching the instance elsewhere",
            operation: .deletePage(EditOperation.DeletePage(pageID: "pgTwo", instances: .detach)),
            changed: wholePage("pgTwo", nodes: ["comp1", "lbl01", "set01", "vSmal", "vLarg", "inst2", "vref1"])
                .union(page("pgOne")).union(["node.inst1"]),
            detaches: true
        ),
        Case(testDescription: "move a page", operation: .movePage(EditOperation.MovePage(pageID: "pgSix", index: 0)), changed: ["pages"]),
        Case(
            testDescription: "rename a page",
            operation: .updatePage(EditOperation.UpdatePage(pageID: "pgTwo", name: "Library", extras: PenExtras(["metadata": .dictionary(["type": .string("x")])]))),
            changed: ["page.pgTwo", "page.pgTwo.header"]
        ),
    ]

    private nonisolated static let structureCases: [Case] = [
        Case(
            testDescription: "move a component to another page",
            operation: .moveNode(EditOperation.MoveNode(nodeID: "comp1", index: 0, pageID: "pgSix")),
            changed: page("pgTwo").union(page("pgSix"))
        ),
        Case(
            testDescription: "reorder a board on its page",
            operation: .moveNode(EditOperation.MoveNode(nodeID: "vref1", index: 0, pageID: nil)),
            changed: page("pgTwo")
        ),
        Case(
            testDescription: "move a nested container to another page's top level",
            operation: .moveNode(EditOperation.MoveNode(nodeID: "empt1", pageID: "pgOne")),
            changed: page("pgOne").union(["page.pgSix", "node.frm01"])
        ),
        Case(
            testDescription: "move a board into a declared-empty frame",
            operation: .moveNode(EditOperation.MoveNode(nodeID: "rect1", newParentID: "hol01", pageID: nil)),
            changed: page("pgOne").union(["node.hol01"])
        ),
        Case(
            testDescription: "insert a board on a later page",
            operation: .insertNode(EditOperation.InsertNode(node: rectangle("new02"), pageID: "pgSix")),
            changed: page("pgSix").union(["node.new02"])
        ),
        Case(
            testDescription: "insert into a declared-empty frame",
            operation: .insertNode(EditOperation.InsertNode(node: rectangle("new03"), parentID: "hol01", pageID: nil)),
            changed: ["page.pgOne", "node.hol01", "node.new03"]
        ),
        Case(
            testDescription: "delete a board",
            operation: .deleteNode(EditOperation.DeleteNode(nodeID: "inst2")),
            changed: page("pgTwo").union(["node.inst2"])
        ),
        Case(
            testDescription: "delete a nested declared-empty group",
            operation: .deleteNode(EditOperation.DeleteNode(nodeID: "empt1")),
            changed: ["page.pgSix", "node.frm01", "node.empt1"]
        ),
        Case(
            testDescription: "replace a subtree",
            operation: .replaceSubtree(EditOperation.ReplaceSubtree(node: PenNode(id: "frm01", common: PenNodeCommon(), kind: .frame(PenNode.FrameData())))),
            changed: ["page.pgSix", "node.frm01", "node.empt1", "node.dsh01"]
        ),
    ]

    private nonisolated static let nodeCases: [Case] = [
        Case(
            testDescription: "replace common properties",
            operation: .updateCommon(EditOperation.UpdateCommon(nodeID: "rect1", common: PenNodeCommon(name: "n"))),
            changed: ["page.pgOne", "node.rect1"]
        ),
        Case(
            testDescription: "drop a declared-empty list",
            operation: .updateKind(EditOperation.UpdateKind(nodeID: "empt1", kind: .group(PenNode.GroupData()), emptyChildren: .absent)),
            changed: ["page.pgSix", "node.empt1"]
        ),
        Case(
            testDescription: "set a property inside a component",
            operation: .setProperties(EditOperation.SetProperties(nodeID: "lbl01", properties: ["kind.content": .string("New")])),
            changed: ["page.pgTwo", "node.lbl01"]
        ),
        Case(
            testDescription: "override a descendant across pages",
            operation: .overrideDescendant(EditOperation.OverrideDescendant(refNodeID: "inst1", descendantID: "lbl01", properties: ["content": .string("Yours")])),
            changed: ["page.pgOne", "node.inst1"]
        ),
        Case(
            testDescription: "override a root across pages",
            operation: .overrideRoot(EditOperation.OverrideRoot(refNodeID: "inst1", properties: ["width": .int(70)])),
            changed: ["page.pgOne", "node.inst1"]
        ),
        Case(
            testDescription: "detach an instance of a component on another page",
            operation: .detachRef(EditOperation.DetachRef(refNodeID: "inst1")),
            changed: page("pgOne").union(["node.inst1"]),
            detaches: true
        ),
    ]

    private nonisolated static let documentCases: [Case] = [
        Case(testDescription: "add a variable", operation: .addVariable(EditOperation.AddVariable(name: "ink", variable: color)), changed: ["doc.variables.ink"]),
        Case(testDescription: "update a variable", operation: .updateVariable(EditOperation.UpdateVariable(name: "brand", variable: color)), changed: ["doc.variables.brand"]),
        Case(testDescription: "remove a variable", operation: .removeVariable(EditOperation.RemoveVariable(name: "gap")), changed: ["doc.variables.gap"]),
        Case(testDescription: "add an import", operation: .addImport(EditOperation.AddImport(alias: "more", path: "more.pen")), changed: ["doc.imports.more"]),
        Case(testDescription: "update an import", operation: .updateImport(EditOperation.UpdateImport(alias: "lib", path: "other.pen")), changed: ["doc.imports.lib"]),
        Case(testDescription: "remove an import", operation: .removeImport(EditOperation.RemoveImport(alias: "kit")), changed: ["doc.imports.kit"]),
        Case(testDescription: "add a theme axis", operation: .addThemeAxis(EditOperation.AddThemeAxis(name: "brandAxis", options: ["a", "b"])), changed: ["doc.themes.brandAxis"]),
        Case(testDescription: "update a theme axis", operation: .updateThemeAxis(EditOperation.UpdateThemeAxis(name: "mode", options: ["light"])), changed: ["doc.themes.mode"]),
        Case(testDescription: "remove a theme axis", operation: .removeThemeAxis(EditOperation.RemoveThemeAxis(name: "density")), changed: ["doc.themes.density"]),
        Case(
            testDescription: "set a root key",
            operation: .setDocumentProperties(EditOperation.SetDocumentProperties(properties: ["extras.custom": .bool(false)])),
            changed: ["doc.custom"]
        ),
    ]

    private static func session() throws -> DocumentSession {
        try DocumentSession(document: PageProofFixture.document(), author: Author(name: "ana", peerID: PeerID(rawValue: "ana")))
    }

    @Test("The fixture comes through the store with its bytes")
    func fixtureSurvivesTheStore() throws {
        let parsed = try PageProofFixture.document()
        #expect(try PageProofFixture.bytes(EditableDocument(from: parsed)) == PenParser.encodeCanonical(parsed))
        let units = try PageProofFixture.units(EditableDocument(from: parsed))
        let held = [
            "page.pgTwo.header", "node.set01", "node.empt1", "node.dsh01", "doc.custom", "doc.variables.gap",
            "doc.themes.density", "doc.imports.kit",
        ]
        #expect(held.allSatisfy { units[$0] != nil }, "\(units.keys.sorted())")
    }

    @Test("An operation changes only what it names, and undo and redo are byte exact", arguments: cases)
    func changesOnlyWhatItNames(testCase: Case) throws {
        let session = try Self.session()
        let original = try PageProofFixture.bytes(session.document)
        let before = try PageProofFixture.units(session.document)

        try session.submit(.local(LocalEdit(operations: [testCase.operation])))

        let edited = try PageProofFixture.bytes(session.document)
        let after = try PageProofFixture.units(session.document)
        var expected = testCase.changed
        if testCase.detaches {
            let copies = Set(after.keys).subtracting(before.keys).filter { $0.hasPrefix("node.") }
            #expect(copies.count == 2, "the copy of the component and of its label")
            #expect(copies.allSatisfy { session.document.pageID(containing: String($0.dropFirst(5))) == "pgOne" })
            expected.formUnion(copies)
        }
        #expect(PageProofFixture.differences(before, after) == expected)

        let undone = try session.submit(.undo)
        #expect(undone.kept.isEmpty && undone.unrestored.isEmpty)
        #expect(try PageProofFixture.bytes(session.document) == original)
        try session.submit(.redo)
        #expect(try PageProofFixture.bytes(session.document) == edited)
        try session.submit(.undo)
        #expect(try PageProofFixture.bytes(session.document) == original)
    }

    @Test("A logged row's inverse, read back from its wire form, is byte exact", arguments: cases)
    func loggedInverseIsExact(testCase: Case) throws {
        let document = try EditableDocument(from: PageProofFixture.document())
        let original = try PageProofFixture.bytes(document)
        let recorder = ActivityRecorder(
            document: document, file: URL(fileURLWithPath: "/tmp/proof.pen"), identity: "ana", batch: "b1"
        )
        let event = try recorder.apply(testCase.operation)
        let edited = try PageProofFixture.bytes(document)
        let row = try JSONDecoder().decode(ActivityEvent.self, from: JSONEncoder().encode(event))

        for step in row.inverse {
            try document.apply(step)
        }
        #expect(try PageProofFixture.bytes(document) == original)
        for step in row.forward {
            try document.apply(step)
        }
        #expect(try PageProofFixture.bytes(document) == edited)
    }
}
