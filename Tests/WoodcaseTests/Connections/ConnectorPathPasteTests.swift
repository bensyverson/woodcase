//
//  ConnectorPathPasteTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A paste maps a connector's ends to the copies' new ids when the connector arrives as a
/// `path` with its ends in `metadata.woodcase.connector` — a clip from Pen.app, or one a
/// file write spelled.
@MainActor
struct ConnectorPathPasteTests {
    private static let connectorMetadata = #"""
    {"type":"woodcase","woodcase":{"endArrowhead":"triangle",
     "connector":{"source":{"path":"rA","anchor":"right"},"target":{"path":"rB","anchor":"left"}}}}
    """#

    private static func endpoints(_ node: PenNode) throws -> [String] {
        guard case let .connection(data) = node.kind else {
            Issue.record("\(node.id) is not a connection")
            throw CancellationError()
        }
        return [data.source.path, data.target.path]
    }

    @Test("The rewriter maps the ends inside a connector path's metadata")
    func rewriterMapsMetadataEnds() throws {
        let plain = try JSONDecoder().decode(PenNode.self, from: Data(#"""
        {"id":"cAB","type":"path","geometry":"M0 0 L10 0","stroke":"#000000"}
        """#.utf8))
        var node = plain
        node.common.metadata = try JSONDecoder().decode(PenMetadata.self, from: Data(Self.connectorMetadata.utf8))
        let rewritten = try PasteRewriter(ids: ["rA": "rA2", "rB": "rB2"], variables: [:], names: [:]).rewrite(node)
        #expect(try Self.endpoints(rewritten) == ["rA2", "rB2"])
    }

    @Test("Pasting a clip whose connector is a path lands a connection between the copies")
    func pasteFromPenClip() throws {
        let target = try PageAddressFixture.document(pages: #"""
        {"type":"page","id":"page","name":"Page 1","children":[
         {"type":"rectangle","id":"rA","x":0,"y":0,"width":40,"height":40},
         {"type":"rectangle","id":"rB","x":200,"y":0,"width":40,"height":40}]}
        """#)
        let clipDocument = try PenParser.parse(#"""
        {"version":"2.26","children":[
         {"type":"page","id":"page","name":"Page 1","children":[
          {"type":"rectangle","id":"rA","x":0,"y":0,"width":40,"height":40},
          {"type":"rectangle","id":"rB","x":200,"y":0,"width":40,"height":40},
          {"type":"path","id":"cAB","x":40,"y":20,"width":160,"height":0,"geometry":"M0 0 l160 0",
           "stroke":"#000000","strokeWidth":2,"metadata":\#(Self.connectorMetadata)}]}]}
        """#)
        let clip = PenClip(document: clipDocument, contentIDs: ["rA", "rB"], connectorIDs: ["cAB"])
        let plan = try clip.plan(into: target, at: .inPlace)
        for operation in plan.operations {
            try target.apply(operation)
        }
        let pasted = target.materialize().allPageChildren
        let copies = pasted.filter {
            if case .rectangle = $0.kind {
                true
            } else {
                false
            }
        }.map(\.id)
        let connection = try #require(pasted.first {
            if case .connection = $0.kind {
                true
            } else {
                false
            }
        })
        let ends = try Self.endpoints(connection)
        #expect(ends.allSatisfy { copies.contains($0) && !["rA", "rB"].contains($0) })
    }
}
