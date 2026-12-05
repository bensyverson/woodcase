//
//  ReactVariantSetViewerTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// The viewer (the kit page) lists a set as one component and shows each resting variant
/// with its states.
struct ReactVariantSetViewerTests {
    private func scaffold() throws -> [GeneratedFile] {
        let document = try SwiftUIFixtures.document("codegen-variant-sets")
        return try ViewerScaffolder.scaffold(
            components: ComponentAnalyzer.analyze(document), pages: PageAnalyzer.analyze(document), packageName: "@test/ui"
        )
    }

    @Test("The viewer's registry holds the set's component")
    func registry() throws {
        let registry = try #require(scaffold().first { $0.path == "viewer/components.ts" }).content
        for name in ["Button", "InfoCard", "Badge"] {
            #expect(registry.contains("import { \(name) } from \"../src/components/\(name)\";"))
        }
        #expect(registry.contains("export const components = { Badge, Button, InfoCard };"))
    }

    @Test("The viewer template draws a specimen per resting variant, from the manifest")
    func specimens() throws {
        let app = try #require(scaffold().first { $0.path == "viewer/App.tsx" }).content
        #expect(app.contains("variants?:"), "the manifest type names a set's variants")
        #expect(app.contains("meta.variants"), "the component view draws them")
    }
}
