//
//  PageSegmentCostTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Naming a node on a later page costs what naming one on the first page does, and the
/// answer follows every edit that changes what a page's segment may be.
@MainActor
struct PageSegmentCostTests {
    @Test("Naming a later page's node does not read every node each time")
    func cost() throws {
        func rects(_ prefix: String) -> String {
            (0 ..< 2100).map {
                #"{"type":"rectangle","id":"\#(prefix)\#($0)","name":"R\#($0)","x":\#($0 * 3),"width":1,"height":1}"#
            }.joined(separator: ",")
        }
        let document = try PageAddressFixture.document(pages: """
        {"type":"page","id":"pgOne","name":"Home","children":[\(rects("a"))]},
        {"type":"page","id":"pgTwo","name":"Parts","children":[\(rects("b"))]}
        """)
        let spent = ContinuousClock().measure {
            for index in 0 ..< 600 {
                _ = document.namePath(of: "b\(index)")
            }
        }
        // Reading every node for each of the 600 paths takes over 200 ms in a debug build;
        // reading them once, about a millisecond.
        #expect(spent < .milliseconds(100), "\(spent)")
    }

    private func document() throws -> EditableDocument {
        try PageAddressFixture.document(pages: #"""
        {"type":"page","id":"pgOne","name":"Home","children":[
         {"type":"frame","id":"crd01","name":"Card","x":0,"y":0,"width":10,"height":10,"layout":"none","children":[]}]},
        {"type":"page","id":"pgTwo","name":"Parts","children":[
         {"type":"rectangle","id":"r0001","name":"Dot","width":1,"height":1}]}
        """#)
    }

    private func rename(_ id: String, _ name: String, in document: EditableDocument) throws {
        try document.apply(.setProperties(EditOperation.SetProperties(nodeID: id, properties: ["common.name": .string(name)])))
    }

    @Test("A first-page node taking the page's name, and giving it back, moves the path")
    func claimedByRename() throws {
        let document = try document()
        #expect(document.namePath(of: "r0001") == "Parts/Dot")
        try rename("crd01", "Parts", in: document)
        #expect(document.namePath(of: "r0001") == "#pgTwo/Dot")
        try rename("crd01", "Card", in: document)
        #expect(document.namePath(of: "r0001") == "Parts/Dot")
    }

    @Test("Inserting, moving and deleting a claiming node moves the path")
    func claimedByPlacement() throws {
        let document = try document()
        #expect(document.namePath(of: "r0001") == "Parts/Dot")
        let claim = PenNode(id: "clm01", common: PenNodeCommon(name: "Parts"), kind: .frame(PenNode.FrameData()))
        try document.apply(.insertNode(EditOperation.InsertNode(node: claim, pageID: nil)))
        #expect(document.namePath(of: "r0001") == "#pgTwo/Dot")
        try document.apply(.moveNode(EditOperation.MoveNode(nodeID: "clm01", pageID: "pgTwo")))
        #expect(document.namePath(of: "r0001") == "Parts/Dot")
        try document.apply(.moveNode(EditOperation.MoveNode(nodeID: "clm01", pageID: "pgOne")))
        #expect(document.namePath(of: "r0001") == "#pgTwo/Dot")
        try document.apply(.deleteNode(EditOperation.DeleteNode(nodeID: "clm01")))
        #expect(document.namePath(of: "r0001") == "Parts/Dot")
    }

    @Test("Renaming and reordering pages moves the path")
    func pageEdits() throws {
        let document = try document()
        #expect(document.namePath(of: "r0001") == "Parts/Dot")
        try document.apply(.updatePage(EditOperation.UpdatePage(pageID: "pgTwo", name: "Other", extras: PenExtras())))
        #expect(document.namePath(of: "r0001") == "Other/Dot")
        #expect(document.namePath(of: "crd01") == "Card")
        try document.apply(.movePage(EditOperation.MovePage(pageID: "pgTwo", index: 0)))
        #expect(document.namePath(of: "r0001") == "Dot")
        #expect(document.namePath(of: "crd01") == "Home/Card")
    }
}
