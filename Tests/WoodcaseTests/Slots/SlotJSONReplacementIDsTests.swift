//
//  SlotJSONReplacementIDsTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// An id a `descendants` replacement entry writes, and those of the nodes inside it, are
/// taken like any other (leaf 4HsM1s): a derived id must not collide with one.
@MainActor
struct SlotJSONReplacementIDsTests {
    private static let json = #"""
    {"version":"2.26","children":[
      {"id":"Cmp","type":"frame","reusable":true,"width":50,"height":30,"children":[
        {"id":"Lbl","type":"text","content":"c"}]},
      {"id":"Host","type":"frame","reusable":true,"width":80,"height":40,"children":[
        {"id":"Inn","type":"ref","ref":"Cmp"}]},
      {"id":"Use","type":"ref","ref":"Host","descendants":{"Inn":{"type":"frame","id":"Repl1","width":7,"height":7,"children":[
        {"id":"ReplKid","type":"text","content":"k"}]}}}
    ]}
    """#

    @Test("A replacement entry's id and its children's ids are in use")
    func idsInUse() throws {
        let document = try EditableDocument(from: PenParser.parse(Data(Self.json.utf8)))
        let taken = document.idsInUse
        #expect(taken.contains("Repl1"))
        #expect(taken.contains("ReplKid"))
    }

    @Test("allIDs lists a replacement entry's id and its children's ids")
    func allIDs() throws {
        let node = try JSONDecoder().decode(AnyCodable.self, from: Data(#"""
        {"id":"Use2","type":"ref","ref":"Host","descendants":{
          "Inn":{"type":"frame","id":"Repl2","children":[{"id":"Kid2","type":"text"}]},
          "Hol":{"children":[{"id":"Fill2","type":"frame"}]}}}
        """#.utf8))
        let ids = SlotJSON.allIDs(in: [node])
        #expect(ids.contains("Repl2"))
        #expect(ids.contains("Kid2"))
        #expect(ids.contains("Fill2"))
        #expect(ids.filter { $0 == "Kid2" }.count == 1)
    }
}
