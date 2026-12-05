//
//  PropertyNearMissTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A property path that is not one answers with the path it was probably meant to be,
/// ahead of a list that no longer runs to dozens of entries.
@MainActor
@Suite("Property near misses")
struct PropertyNearMissTests {
    private func message(for key: String) throws -> String {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/addressing.pen")
        let doc = try EditableDocument(from: PenParser.parse(contentsOf: url))
        let error = EditingError.unknownProperty(nodeID: "Ttl01", key: key, nodeType: "text")
        return BatchErrorMessage.describe(error, in: doc, dialect: .command(file: "d.pen"))
    }

    @Test("A bare property name leads with the path that ends in it")
    func bareName() throws {
        let text = try message(for: "content")
        #expect(text.contains("did you mean `kind.content`?"), "\(text)")
    }

    @Test("A mistyped path leads with the near path")
    func typo() throws {
        let text = try message(for: "kind.contnet")
        #expect(text.contains("did you mean `kind.content`?"), "\(text)")
        let lead = try #require(text.range(of: "did you mean"))
        let list = try #require(text.range(of: "accepts"))
        #expect(lead.lowerBound < list.lowerBound, "the suggestion comes before the list: \(text)")
    }

    @Test("The list that follows is capped and says where the rest is")
    func capped() throws {
        let text = try message(for: "qqqqqq")
        #expect(!text.contains("did you mean"), "\(text)")
        let listed = text.components(separatedBy: "`").count / 2
        #expect(listed <= 16, "\(listed) backticked items: \(text)")
        #expect(text.contains("woodcase schema text"), "\(text)")
        #expect(text.contains("`kind.content`"), "the node's own paths come first: \(text)")
    }
}
