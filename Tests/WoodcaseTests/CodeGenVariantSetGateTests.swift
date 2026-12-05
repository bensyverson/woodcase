//
//  CodeGenVariantSetGateTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Until an emitter opts in to variants sets (SwiftUI has), it draws a set's instances inlined and emits
/// nothing for the set itself, whatever the analyzer yields.
struct CodeGenVariantSetGateTests {
    private static let setNames = ["Button", "InfoCard", "Badge"]

    private func inputs() throws -> (document: PenDocument, all: [ComponentDefinition], plain: [ComponentDefinition]) {
        let document = try SwiftUIFixtures.document("codegen-variant-sets")
        let all = ComponentAnalyzer.analyze(document)
        return (document, all, all.filter { !$0.isVariantSet })
    }

    @Test("React emits nothing for a set, and the same files as when it is given none")
    func react() throws {
        let (document, all, plain) = try inputs()
        let emit = { (components: [ComponentDefinition]) in
            ReactEmitter.emit(
                document: document, components: components, pages: PageAnalyzer.analyze(document),
                theme: ThemeAnalyzer.analyze(document)
            ).files
        }
        let files = emit(all)
        #expect(files.map(\.path) == emit(plain).map(\.path))
        #expect(files.map(\.content) == emit(plain).map(\.content))
        for name in Self.setNames {
            #expect(!files.contains { $0.path == "components/\(name).tsx" })
        }
        let manifest = try #require(files.first { $0.path == "manifest.json" }).content
        #expect(!manifest.contains("\"Button\""))
        let screen = try #require(files.first { $0.path == "pages/Screen.tsx" }).content
        #expect(!screen.contains("<Button"))
    }

    @Test("Asking for a set by id draws a view of its node in React, and the set's own view in SwiftUI")
    func selection() throws {
        let document = try SwiftUIFixtures.document("codegen-variant-sets")
        for (language, role) in [(CodeLanguage.react, DefinitionCode.Role.view), (.swiftUI, .component)] {
            let code = try CodeGeneration.code(for: ["setButton", "screen"], in: document, language: language)
            #expect(code.map(\.id) == ["setButton", "screen"])
            #expect(code.map(\.role) == [role, .view])
        }
    }
}
