//
//  PageAddressFixture.swift
//  WoodcaseTests
//

import Foundation
@testable import Woodcase

/// A two-page document for the addressing and read tests.
///
/// The first page, `Home`, holds a `Card` frame with a `Title`; the second, `Parts`,
/// holds a `Button` component with a `Label`, a `Card` frame of its own, a `Hero`, and an
/// instance `Chip` of the component.
@MainActor
enum PageAddressFixture {
    static let json = #"""
    {"version":"2.26","children":[
     {"type":"page","id":"pgOne","name":"Home","children":[
      {"type":"frame","id":"crd01","name":"Card","x":0,"y":0,"width":100,"height":100,"layout":"none","children":[
       {"type":"text","id":"ttl01","name":"Title","content":"Hi","fill":"#000000"}]}]},
     {"type":"page","id":"pgTwo","name":"Parts","children":[
      {"type":"frame","id":"btn01","name":"Button","reusable":true,"x":0,"y":0,"width":80,"height":40,"layout":"none","children":[
       {"type":"text","id":"lbl01","name":"Label","content":"Go","fill":"#000000"}]},
      {"type":"frame","id":"crd02","name":"Card","x":200,"y":0,"width":50,"height":50,"layout":"none","children":[]},
      {"type":"frame","id":"hro01","name":"Hero","x":400,"y":0,"width":50,"height":50,"layout":"none","children":[]},
      {"type":"ref","id":"chp01","name":"Chip","ref":"btn01","x":600,"y":0}]}
    ]}
    """#

    static func document() throws -> EditableDocument {
        try EditableDocument(from: PenParser.parse(json))
    }

    /// A document whose pages are written as given.
    static func document(pages: String) throws -> EditableDocument {
        try EditableDocument(from: PenParser.parse(#"{"version":"2.26","children":[\#(pages)]}"#))
    }

    /// A one-page document: a `Card` with a `Title` on the default page.
    static func singlePage() throws -> EditableDocument {
        try document(pages: #"""
        {"type":"page","id":"page","name":"Page 1","children":[
         {"type":"frame","id":"crd01","name":"Card","x":0,"y":0,"width":100,"height":100,"layout":"none","children":[
          {"type":"text","id":"ttl01","name":"Title","content":"Hi","fill":"#000000"}]}]}
        """#)
    }
}
