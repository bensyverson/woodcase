//
//  PageVerbFixture.swift
//  WoodcaseTests
//

import Foundation
@testable import Woodcase

/// A two-page document for the page verbs and the deletes that strand instances.
///
/// `Home` holds a `Board`, and instances of two components of the second page: `Button`
/// (a board there) and `Chip` (nested in the `Library` board). `Chip` places an instance
/// of `Dot`, also nested in `Library`, which nothing else uses. `Library` also holds
/// `Local`, a component only `Library` itself places.
@MainActor
enum PageVerbFixture {
    static let pages = #"""
    {"type":"page","id":"pgOne","name":"Home","children":[
     {"type":"frame","id":"brd01","name":"Board","x":0,"y":0,"width":100,"height":100},
     {"type":"ref","id":"ins01","name":"Go","ref":"cmp01","x":200,"y":0},
     {"type":"ref","id":"ins02","name":"Tag","ref":"chp01","x":400,"y":0}]},
    {"type":"page","id":"pgTwo","name":"Parts","children":[
     {"type":"frame","id":"cmp01","name":"Button","reusable":true,"x":0,"y":0,"width":80,"height":40},
     {"type":"frame","id":"lib01","name":"Library","x":200,"y":0,"width":300,"height":300,"layout":"none","children":[
      {"type":"frame","id":"chp01","name":"Chip","reusable":true,"x":10,"y":10,"width":40,"height":20,"layout":"none","children":[
       {"type":"ref","id":"dts01","name":"Mark","ref":"dot01","x":0,"y":0}]},
      {"type":"frame","id":"dot01","name":"Dot","reusable":true,"x":100,"y":10,"width":8,"height":8},
      {"type":"frame","id":"loc01","name":"Local","reusable":true,"x":10,"y":100,"width":20,"height":20},
      {"type":"ref","id":"ins03","name":"Use","ref":"loc01","x":60,"y":100}]}]}
    """#

    static func document() throws -> EditableDocument {
        try PageAddressFixture.document(pages: pages)
    }

    static func layout(_ document: EditableDocument) -> PenLayoutState {
        PenLayoutState(document: PenVariableResolver.resolve(document.expandedDocument().0))
    }

    static func apply(_ operations: [EditOperation], to document: EditableDocument) throws {
        for operation in operations {
            try document.apply(operation)
        }
    }
}
