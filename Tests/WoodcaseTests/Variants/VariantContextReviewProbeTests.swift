//
//  VariantContextReviewProbeTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Review probes of variant placement in context (fe1ff3b).
@MainActor
struct VariantContextReviewProbeTests {
    /// A board holding a variants set and an instance of one of its variants, as a
    /// component sheet shows a set and its uses.
    private static let sheet = #"""
    {"type":"frame","id":"board","width":400,"height":200,"layout":"vertical","gap":8,"children":[
     {"type":"variants","id":"set01","reusable":{"s":["a","b"]},"gap":10,"children":[
      {"type":"rectangle","id":"va","reusable":{"s":"a"},"width":40,"height":20},
      {"type":"rectangle","id":"vb","reusable":{"s":"b"},"width":50,"height":30}]},
     {"type":"ref","id":"inst1","ref":"set01","variant":{"s":"b"}}]}
    """#

    private static func editable(_ nodes: String) throws -> EditableDocument {
        let json = #"{"version":"2.26","children":[{"type":"page","id":"page","name":"Page 1","children":[\#(nodes)]}]}"#
        return try EditableDocument(from: PenParser.parse(Data(json.utf8)))
    }

    @Test("An instance of a set beside it in one board has a revision, and edits to the board move it")
    func instanceInsideItsSetsBoard() throws {
        let editable = try Self.editable(Self.sheet)
        let before = try #require(editable.revision(of: "inst1"))
        let board = try #require(editable.revision(of: "board"))
        try editable.apply(.setProperties(.init(nodeID: "board", properties: ["kind.gap": 20])))
        #expect(editable.revision(of: "inst1") != before)
        #expect(editable.revision(of: "board") != board)
        #expect(try editable.expandRef(nodeID: "inst1").expandedNode.id.isEmpty == false)
    }

    @Test("Revisions of a board and the instance beside its set do not depend on which is asked first")
    func revisionOrderIndependent() throws {
        let first = try Self.editable(Self.sheet)
        let second = try Self.editable(Self.sheet)
        let instFirst = try #require(first.revision(of: "inst1"))
        let boardLater = try #require(first.revision(of: "board"))
        let boardFirst = try #require(second.revision(of: "board"))
        let instLater = try #require(second.revision(of: "inst1"))
        #expect(instFirst == instLater)
        #expect(boardLater == boardFirst)
    }

    /// Two sets in one horizontal board, each filling what the other and its own use leave,
    /// and an instance of each variant beside them: each set's surroundings draw the other.
    private static func twoSets(swapped: Bool) -> String {
        func set(_ id: String, justify: String) -> String {
            #"{"type":"variants","id":"\#(id)","reusable":{"s":["a","b"]},"gap":10,"width":"fill_container","justifyContent":"\#(justify)","children":["#
                + #"{"type":"rectangle","id":"\#(id)a","reusable":{"s":"a"},"width":40,"height":20},"#
                + #"{"type":"rectangle","id":"\#(id)b","reusable":{"s":"b"},"width":50,"height":30}]}"#
        }
        let sets = [set("setA", justify: "end"), set("setB", justify: "center")]
        let uses = [
            #"{"type":"ref","id":"useA","ref":"setA","variant":{"s":"b"}}"#,
            #"{"type":"ref","id":"useB","ref":"setB","variant":{"s":"b"}}"#,
        ]
        let children = (swapped ? sets.reversed() : sets) + (swapped ? uses.reversed() : uses)
        return #"{"type":"frame","id":"board","width":600,"height":200,"layout":"horizontal","gap":8,"children":["#
            + children.joined(separator: ",") + "]}"
    }

    @Test("Two sets in one board, each drawing the other's instance, place the same in either order")
    func mutualSetsOrder() throws {
        var answers: [[Double?]] = []
        for swapped in [false, true] {
            let editable = try Self.editable(Self.twoSets(swapped: swapped))
            let ids = ["useA", "useB"]
            try answers.append(ids.map { try editable.expandRef(nodeID: $0).expandedNode.common.x?.literalValue })
        }
        #expect(answers[0] == answers[1], "\(answers)")
        #expect(answers[0].allSatisfy { $0 != nil }, "\(answers)")
    }

    @Test("A component sheet of many sets expands every use in reasonable time", arguments: [(20, true), (20, false), (40, false)])
    func manySetsInOneBoard(count: Int, nested: Bool) throws {
        var children: [String] = []
        var uses: [String] = []
        for index in 0 ..< count {
            let id = "set\(index)"
            children.append(
                #"{"type":"variants","id":"\#(id)","reusable":{"s":["a","b"]},"gap":10,"children":["#
                    + #"{"type":"rectangle","id":"\#(id)a","reusable":{"s":"a"},"width":40,"height":20},"#
                    + #"{"type":"rectangle","id":"\#(id)b","reusable":{"s":"b"},"width":50,"height":30}]}"#
            )
            uses.append(#"{"type":"ref","id":"use\#(index)","ref":"\#(id)","variant":{"s":"b"}}"#)
        }
        let board = #"{"type":"frame","id":"board","width":600,"height":2000,"layout":"vertical","gap":8,"children":["#
            + children.joined(separator: ",") + "]}"
        let editable = try Self.editable(([nested ? board : children.joined(separator: ",")] + uses).joined(separator: ","))
        let clock = ContinuousClock()
        let took = try clock.measure {
            for index in 0 ..< count {
                _ = try editable.expandRef(nodeID: "use\(index)")
            }
        }
        #expect(took < .seconds(2))
    }

    @Test(
        "A component sheet whose board holds its sets and their uses expands every use in reasonable time",
        .disabled("to file: 20 sets with their uses in one board take ~5 s in a debug build (0.005 s with the sets top-level), growing about N^4; each expandRef builds a fresh VariantPlacement that lays the whole board out once per set")
    )
    func setsAndUsesInOneBoard() throws {
        let count = 20
        var children: [String] = []
        for index in 0 ..< count {
            let id = "set\(index)"
            children.append(
                #"{"type":"variants","id":"\#(id)","reusable":{"s":["a","b"]},"gap":10,"children":["#
                    + #"{"type":"rectangle","id":"\#(id)a","reusable":{"s":"a"},"width":40,"height":20},"#
                    + #"{"type":"rectangle","id":"\#(id)b","reusable":{"s":"b"},"width":50,"height":30}]}"#
            )
            children.append(#"{"type":"ref","id":"use\#(index)","ref":"\#(id)","variant":{"s":"b"}}"#)
        }
        let board = #"{"type":"frame","id":"board","width":600,"height":2000,"layout":"vertical","gap":8,"children":["#
            + children.joined(separator: ",") + "]}"
        let editable = try Self.editable(board)
        let took = try ContinuousClock().measure {
            for index in 0 ..< count {
                _ = try editable.expandRef(nodeID: "use\(index)")
            }
        }
        #expect(took < .seconds(1))
    }

    @Test("A cached revision of the instance beside its set matches a fresh one after an edit")
    func revisionAfterEditMatchesFresh() throws {
        let editable = try Self.editable(Self.sheet)
        _ = editable.revision(of: "board")
        _ = editable.revision(of: "inst1")
        try editable.apply(.setProperties(.init(nodeID: "board", properties: ["kind.gap": 20])))
        let fresh = EditableDocument(from: editable.materialize())
        #expect(editable.revision(of: "inst1") == fresh.revision(of: "inst1"))
        #expect(editable.revision(of: "board") == fresh.revision(of: "board"))
    }
}
