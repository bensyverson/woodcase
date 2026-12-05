//
//  CodeGenVariantSetGateTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Both emitters have opted in to variants sets: a set asked for by id is the set's own
/// component, not a view of its node.
struct CodeGenVariantSetGateTests {
    @Test("Asking for a set by id draws the set's own component in React and SwiftUI")
    func selection() throws {
        let document = try SwiftUIFixtures.document("codegen-variant-sets")
        for language in [CodeLanguage.react, .swiftUI] {
            let code = try CodeGeneration.code(for: ["setButton", "screen"], in: document, language: language)
            #expect(code.map(\.id) == ["setButton", "screen"])
            #expect(code.map(\.role) == [.component, .view], "\(language)")
        }
    }
}
