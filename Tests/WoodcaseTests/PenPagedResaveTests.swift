//
//  PenPagedResaveTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A hand-built two-page file with variants, `ref.variant`, axis-map `reusable` and
/// `strokeDash` round-trips through Woodcase, and Pen 0.3.22's re-save of it
/// (`pages-variants.pen-saved.pen`) differs only as listed here.
struct PenPagedResaveTests {
    private func fixture(_ name: String) throws -> Data {
        try Data(contentsOf: PenMigrationManifest.folder.appending(path: name))
    }

    private func written(_ data: Data) throws -> AnyCodable {
        try JSONDifference.value(PenParser.encodeCanonical(PenParser.parse(data)))
    }

    @Test("Woodcase writes the file back as it was written")
    func roundTrips() throws {
        let data = try fixture("pages-variants.pen")
        #expect(try JSONDifference.lines(from: JSONDifference.value(data), to: written(data)) == [])
    }

    @Test("Pen's save adds a token and the position the variants set left out, and nothing else")
    func penResave() throws {
        let ours = try written(fixture("pages-variants.pen"))
        let pen = try JSONDifference.value(fixture("pages-variants.pen-saved.pen"))
        var differences = JSONDifference.lines(from: ours, to: pen)
        // Pen stamps every save with a new token.
        differences.removeAll { $0.hasPrefix("+ fileToken ") }
        #expect(differences == [
            "+ children[1].children[0].x 0",
            "+ children[1].children[0].y 0",
        ])
    }

    @Test("Reading Pen's save writes it back, token included")
    func readsPenSave() throws {
        let data = try fixture("pages-variants.pen-saved.pen")
        #expect(try JSONDifference.lines(from: JSONDifference.value(data), to: written(data)) == [])
    }
}
