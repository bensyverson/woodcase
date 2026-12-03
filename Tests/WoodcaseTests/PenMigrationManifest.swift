//
//  PenMigrationManifest.swift
//  WoodcaseTests
//

import Foundation
@testable import Woodcase

/// The committed record of Pen's re-save of the fixtures, written by
/// `scripts/pen-migration-manifest`.
struct PenMigrationManifest: Friendly {
    /// One fixture's record, or why Pen gave none.
    struct Fixture: Friendly {
        struct Page: Friendly {
            var id: String?
            var name: String?
            var nodes: [String]
        }

        var version: String?
        var pages: [Page]?
        var failed: String?
    }

    /// The `pen` CLI that saved the fixtures.
    var pen: String

    /// The records, by path under the fixtures folder.
    var fixtures: [String: Fixture]

    /// The folder the fixtures are copied to in the test bundle.
    static var folder: URL {
        Bundle.module.bundleURL.appending(path: "Contents/Resources/Fixtures", directoryHint: .isDirectory)
    }

    /// The committed manifest.
    static func load() throws -> PenMigrationManifest {
        guard let url = Bundle.module.url(
            forResource: "pen-migration-manifest", withExtension: "json", subdirectory: "Fixtures"
        ) else { throw CocoaError(.fileNoSuchFile) }
        return try JSONDecoder().decode(PenMigrationManifest.self, from: Data(contentsOf: url))
    }
}
