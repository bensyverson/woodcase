//
//  VariantLastMemberTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Pen removes a set with no variants, and calls a ref to it invalid.
@MainActor
struct VariantLastMemberTests {
    @Test("The last variant of an instanced set is not deleted out from under it", .disabled("Open: not yet guarded"))
    func lastVariant() throws {
        let document = try VariantFixture.editable(VariantFixture.set + #",{"type":"ref","id":"inst1","ref":"set01","x":200}"#)
        try document.apply(.deleteNode(.init(nodeID: "vb")))
        #expect(throws: EditingError.self) {
            try document.apply(.deleteNode(.init(nodeID: "va")))
        }
    }
}
