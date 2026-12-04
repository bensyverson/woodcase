//
//  VariantFixture.swift
//  WoodcaseTests
//

import Foundation
@testable import Woodcase

/// A small variants set, two variants holding a same-named node each, for the tests of
/// what writes, merges and copies do to sets.
@MainActor
enum VariantFixture {
    static let set = #"""
    {"type":"variants","id":"set01","name":"Chip","reusable":{"s":["a","b"]},"children":[
     {"type":"frame","id":"va","name":"A","reusable":{"s":"a"},"width":40,"height":20,"children":[
      {"type":"rectangle","id":"ka","name":"K","width":4,"height":4}]},
     {"type":"frame","id":"vb","name":"B","reusable":{"s":"b"},"width":80,"height":30,"children":[
      {"type":"rectangle","id":"kb","name":"K","width":6,"height":6}]}]}
    """#

    /// The same subtree with the set written as a plain frame.
    static let plainFrame = set
        .replacingOccurrences(of: #""type":"variants""#, with: #""type":"frame""#)
        .replacingOccurrences(of: #","reusable":{"s":["a","b"]}"#, with: "")

    /// A document of one page holding the given nodes, as JSON, in an editing store.
    static func editable(_ nodes: String) throws -> EditableDocument {
        try EditableDocument(from: VariantProbe.parse(nodes))
    }
}
