//
//  NativeDashVariantSetTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// The nodes of a variants set, which Woodcase keeps as written but does not model, hold a
/// dash natively from the parse on, so a write upgrades theirs too; nothing else in the
/// set changes.
@MainActor
struct NativeDashVariantSetTests {
    private static func file(_ children: String) -> Data {
        Data(#"{"version":"2.26","children":[{"type":"page","id":"page","name":"Page 1","children":[{"type":"variants","id":"Var01","children":[\#(children)]}]}]}"#.utf8)
    }

    /// The set's children as a write of the parsed file has them.
    private static func written(_ children: String) throws -> NSArray {
        let data = try PenParser.encodeForFile(PenParser.parse(file(children)))
        let root = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let pages = try #require(root["children"] as? [[String: Any]])
        let nodes = try #require(pages.first?["children"] as? [[String: Any]])
        return try #require(nodes.first?["children"] as? NSArray)
    }

    private static func json(_ children: String) throws -> NSArray {
        try #require(JSONSerialization.jsonObject(with: Data("[\(children)]".utf8)) as? NSArray)
    }

    private static func dashMetadata(_ value: String, beside other: String = "") -> String {
        #""metadata":{"type":"woodcase","woodcase":{"strokeDash":\#(value)\#(other)}}"#
    }

    @Test("A metadata dash inside a variants set is written natively, the rest as it was")
    func upgraded() throws {
        let before = [
            #"{"type":"rectangle","id":"Vrc01","width":10,\#(Self.dashMetadata("[8,4]", beside: #","locked":true"#))}"#,
            #"{"type":"frame","id":"Vfr01","custom":{"strokeDash":1},"children":[{"type":"ellipse","id":"Vel01",\#(Self.dashMetadata("[2]"))}]}"#,
            #"{"type":"ref","id":"Vrf01","ref":"Vrc01",\#(Self.dashMetadata("null")),"descendants":{"x":{\#(Self.dashMetadata("[3]"))}}}"#,
            #"{"type":"rectangle","id":"Vrc02",\#(Self.dashMetadata("null"))}"#,
            #"{"type":"text","id":"Vtx01","content":"a",\#(Self.dashMetadata("[1]"))}"#,
        ].joined(separator: ",")
        let after = [
            #"{"type":"rectangle","id":"Vrc01","width":10,"strokeDash":[8,4],"metadata":{"type":"woodcase","woodcase":{"locked":true}}}"#,
            #"{"type":"frame","id":"Vfr01","custom":{"strokeDash":1},"children":[{"type":"ellipse","id":"Vel01","strokeDash":[2]}]}"#,
            #"{"type":"ref","id":"Vrf01","ref":"Vrc01","strokeDash":[],"descendants":{"x":{"strokeDash":[3]}}}"#,
            #"{"type":"rectangle","id":"Vrc02"}"#,
            #"{"type":"text","id":"Vtx01","content":"a",\#(Self.dashMetadata("[1]"))}"#,
        ].joined(separator: ",")
        #expect(try Self.written(before) == Self.json(after))
    }

    @Test("A native dash beside a differing metadata one in a variants set is kept, the other shadowed")
    func shadowed() throws {
        let before = #"{"type":"rectangle","id":"Vrc01","strokeDash":[9],\#(Self.dashMetadata("[8,4]"))}"#
        let after = #"{"type":"rectangle","id":"Vrc01","strokeDash":[9],"metadata":{"type":"woodcase","woodcase":{"shadowedStrokeDash":[8,4]}}}"#
        #expect(try Self.written(before) == Self.json(after))
    }

    @Test("A variants set is held as its file is read back")
    func heldAsWritten() throws {
        let children = #"{"type":"rectangle","id":"Vrc01",\#(Self.dashMetadata("[8,4]"))}"#
        let document = try EditableDocument(from: PenParser.parse(Self.file(children)))
        let reread = try EditableDocument(from: PenParser.parse(PenParser.encodeForFile(document.materialize())))
        #expect(reread.documentRevision == document.documentRevision)
        #expect(try Self.written(children) == Self.json(#"{"type":"rectangle","id":"Vrc01","strokeDash":[8,4]}"#))
    }
}
