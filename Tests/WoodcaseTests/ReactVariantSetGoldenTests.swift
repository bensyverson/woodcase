//
//  ReactVariantSetGoldenTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Goldens for what React writes for `codegen-variant-sets.pen`: the three sets as
/// components, the stylesheet that scopes each resting variant's states, and the page whose
/// instances call them. Regenerate with `UPDATE_GOLDEN=1 swift test --filter "ReactEmitter.*Tests|ReactVariantSetGoldenTests"`,
/// then read the diff.
struct ReactVariantSetGoldenTests {
    private static let goldens: [(path: String, name: String)] = [
        ("components/Button.tsx", "Button.tsx"),
        ("components/InfoCard.tsx", "InfoCard.tsx"),
        ("components/Badge.tsx", "Badge.tsx"),
        ("pages/Screen.tsx", "Screen.tsx"),
        ("states.css", "states.css"),
    ]

    @Test("Each file matches its golden", arguments: goldens.map(\.name))
    func matchesGolden(name: String) throws {
        let run = try ReactVariantSetEmitTests.run()
        let path = try #require(Self.goldens.first { $0.name == name }).path
        try GoldenFile.assert(run.content(path), name: name, subdirectory: "variant-sets")
    }
}
