//
//  PageSpaceFixture.swift
//  WoodcaseTests
//

import Foundation
@testable import Woodcase

/// Two pages whose boards share coordinates, for the tests that no layout, query or
/// picture treats them as one canvas.
///
/// Page `pgOne` holds `redA1` (0,0 100×100, red) and `grnA2` (200,0, green), a connection
/// between them (`cnOne`) and one whose target is on the other page (`cnCrs`). Page
/// `pgTwo` holds `bluB1` (50,50 100×100, blue, so it lies over `redA1`) with a child
/// `dot01`, `bluB2` (100,100, which really overlaps `bluB1`), `bluB3` (400,50) and a
/// connection from `bluB1` to `bluB3` (`cnTwo`).
enum PageSpaceFixture {
    static let json = Data(#"""
    {"version":"2.26","children":[
    {"type":"page","id":"pgOne","name":"Home","children":[
     {"type":"frame","id":"redA1","name":"Card","width":100,"height":100,"fill":"#ff0000"},
     {"type":"frame","id":"grnA2","name":"Other","x":200,"width":100,"height":100,"fill":"#00ff00"},
     {"type":"connection","id":"cnOne","source":{"path":"redA1","anchor":"right"},
      "target":{"path":"grnA2","anchor":"left"},"stroke":"#000000","strokeWidth":4},
     {"type":"connection","id":"cnCrs","source":{"path":"redA1","anchor":"bottom"},
      "target":{"path":"bluB3","anchor":"top"},"stroke":"#000000","strokeWidth":4}]},
    {"type":"page","id":"pgTwo","name":"Parts","children":[
     {"type":"frame","id":"bluB1","name":"Card","x":50,"y":50,"width":100,"height":100,"fill":"#0000ff",
      "layout":"none","children":[
      {"type":"rectangle","id":"dot01","x":10,"y":10,"width":20,"height":20,"fill":"#ffffff"}]},
     {"type":"frame","id":"bluB2","name":"Under","x":100,"y":100,"width":100,"height":100},
     {"type":"frame","id":"bluB3","name":"Far","x":400,"y":50,"width":100,"height":100,"fill":"#0000ff"},
     {"type":"connection","id":"cnTwo","source":{"path":"bluB1","anchor":"right"},
      "target":{"path":"bluB3","anchor":"left"},"stroke":"#000000","strokeWidth":4}]}]}
    """#.utf8)

    static func document() throws -> PenDocument {
        try PenParser.parse(json)
    }

    /// The document as the layout engine reads it.
    static func settled() throws -> (document: PenDocument, rects: [String: PenRect]) {
        let document = try PenVariableResolver.resolve(PenRefExpander.expand(document()))
        return (document, PenLayoutEngine.layout(document))
    }
}
