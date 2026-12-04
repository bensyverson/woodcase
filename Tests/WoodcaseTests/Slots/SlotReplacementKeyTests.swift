//
//  SlotReplacementKeyTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// What a key naming a replacement entry's id does in the instance that writes the entry,
/// which is why re-iding the entry leaves such a key alone.
struct SlotReplacementKeyTests {
    private static func document(_ descendants: String) throws -> PenDocument {
        let text = #"""
        {"version":"2.26","children":[
          {"type":"frame","id":"Comp","reusable":true,"layout":"vertical","children":[
            {"type":"frame","id":"Slot","layout":"vertical","width":50,"height":50}]},
          {"type":"ref","id":"Inst","ref":"Comp","descendants":\#(descendants)}
        ]}
        """#
        return try PenParser.parse(Data(text.utf8))
    }

    private static func expandedName(_ id: String, in document: PenDocument) -> String? {
        let expanded = PenRefExpander.expand(document, for: .canvas)
        return PenLayoutEngine.node(id: id, in: expanded.allPageChildren)?.common.name
    }

    @Test("A key in the same instance that names its replacement entry's id applies to nothing")
    func sameInstanceEntryKeyIsDead() throws {
        let doc = try Self.document(#"""
        {"Slot":{"type":"frame","id":"Entry","name":"written","width":5,"height":5},
         "Entry":{"name":"renamed"}}
        """#)
        // The node sits at the slot's own path; nothing is addressed by the entry's id.
        #expect(Self.expandedName("Inst/Slot", in: doc) == "written")
        #expect(Self.expandedName("Inst/Entry", in: doc) == nil)
    }

    @Test("A key in the same instance that names a fill child's id applies to nothing")
    func sameInstanceFillChildKeyIsDead() throws {
        let doc = try Self.document(#"""
        {"Slot":{"children":[{"type":"rectangle","id":"Kid","name":"written","width":5,"height":5}]},
         "Kid":{"name":"renamed"}}
        """#)
        #expect(Self.expandedName("Inst/Kid", in: doc) == "written")
    }

    @Test("Renumbering a replacement entry records the rename a caller maps outside keys through")
    func renumberRecordsEntryRename() throws {
        let value = try JSONDecoder().decode(AnyCodable.self, from: Data("""
        {"type": "ref", "id": "Pasted", "ref": "Comp", "descendants": {
          "Slot": {"type": "frame", "id": "Entry"}}}
        """.utf8))
        var taken: Set = ["Entry", "Pasted"]
        var renames: [String: String] = [:]
        _ = SlotJSON.renumbered(value, oldBase: "", newBase: "", taken: &taken, renames: &renames)
        let renamedEntry = try #require(renames["Pasted/Entry"])
        #expect(renamedEntry != "Pasted/Entry")
    }
}
