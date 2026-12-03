//
//  PageProofFixture.swift
//  WoodcaseTests
//

import Foundation
@testable import Woodcase

/// The three-page document the multi-page safety proof runs on, and its canonical bytes
/// taken apart unit by unit.
///
/// The fixture holds what a careless writer loses: a variants set and a ref to it, extras
/// on two pages, a node and the root, a component on one page with instances on that
/// page and another, declared-empty containers, a `strokeDash` written on a node, and
/// every document table.
enum PageProofFixture {
    static let json = Data(#"""
    {"version":"2.26","custom":{"kept":true},
     "variables":{"brand":{"type":"color","value":"#ff0000"},"gap":{"type":"number","value":8}},
     "themes":{"mode":["light","dark"],"density":["roomy","tight"]},
     "imports":{"lib":"lib.pen","kit":"kit.pen"},
     "children":[
     {"type":"page","id":"pgOne","name":"Home","children":[
      {"type":"rectangle","id":"rect1","width":5,"height":5,"fill":"$brand"},
      {"type":"ref","id":"inst1","ref":"comp1","x":20,"descendants":{"lbl01":{"content":"Mine"}}},
      {"type":"frame","id":"hol01","width":30,"height":30,"children":[]}]},
     {"type":"page","id":"pgTwo","name":"Parts","metadata":{"type":"x"},"children":[
      {"type":"frame","id":"comp1","reusable":true,"width":50,"height":50,"children":[
       {"type":"text","id":"lbl01","content":"Label"}]},
      {"type":"variants","id":"set01","name":"Chip","gap":10,"reusable":{"size":["small","large"]},"children":[
       {"type":"frame","id":"vSmal","reusable":{"size":"small"},"width":40,"height":20},
       {"type":"frame","id":"vLarg","reusable":{"size":"large"},"width":120,"height":40}]},
      {"type":"ref","id":"inst2","ref":"comp1","x":90},
      {"type":"ref","id":"vref1","ref":"set01","variant":{"size":"large"},"y":90}]},
     {"type":"page","id":"pgSix","name":"Other","zz":[1,2],"children":[
      {"type":"frame","id":"frm01","width":90,"height":90,"strange":"kept","children":[
       {"type":"group","id":"empt1","children":[]},
       {"type":"rectangle","id":"dsh01","width":8,"height":8,"stroke":"#000000","strokeWidth":2,"strokeDash":[8,4]}]}]}]}
    """#.utf8)

    static func document() throws -> PenDocument {
        try PenParser.parse(json)
    }

    static func bytes(_ document: EditableDocument) throws -> Data {
        try PenParser.encodeCanonical(document.materialize())
    }

    /// The canonical bytes of every part of a document, each under a name:
    /// `pages` (their order); `page.<id>` (the page whole), `page.<id>.header` and
    /// `page.<id>.roots`; `node.<id>` (the node's own content and the ids of its
    /// children, not their content); and `doc.<key>`, one per entry for the tables.
    static func units(_ document: EditableDocument) throws -> [String: Data] {
        let whole = document.materialize()
        var units: [String: Data] = [:]
        units["pages"] = Data(whole.pages.map(\.id).joined(separator: ",").utf8)
        for page in whole.pages {
            units["page.\(page.id)"] = try PenParser.encodeCanonical(PenDocument(version: "2.26", pages: [page]))
            var header = page
            header.children = []
            units["page.\(page.id).header"] = try PenParser.encodeCanonical(PenDocument(version: "2.26", pages: [header]))
            units["page.\(page.id).roots"] = Data(page.children.map(\.id).joined(separator: ",").utf8)
            var pending = page.children
            while let node = pending.popLast() {
                pending += node.kind.inlineChildren
                var shallow = node
                shallow.kind = node.kind.withChildren(node.kind.inlineChildrenIfPresent.map { children in
                    children.map { PenNode(id: $0.id, common: PenNodeCommon(), kind: .rectangle(PenNode.RectangleData())) }
                })
                units["node.\(node.id)"] = try PenParser.encodeCanonical(
                    PenDocument(version: "2.26", pages: [PenPage(children: [shallow])])
                )
            }
        }
        var bare = whole
        bare.pages = [PenPage()]
        let members = try JSONDecoder().decode(AnyCodable.self, from: PenParser.encodeCanonical(bare))
        guard case let .dictionary(object) = members else { return units }
        for (key, value) in object where key != "children" {
            if ["variables", "themes", "imports"].contains(key), case let .dictionary(table) = value {
                for (name, entry) in table {
                    units["doc.\(key).\(name)"] = try PenParser.encodeCanonical([entry])
                }
            } else {
                units["doc.\(key)"] = try PenParser.encodeCanonical([value])
            }
        }
        return units
    }

    /// The names of the units that differ between two takes, one side only included.
    static func differences(_ before: [String: Data], _ after: [String: Data]) -> Set<String> {
        Set(before.keys).union(after.keys).filter { before[$0] != after[$0] }
    }
}
