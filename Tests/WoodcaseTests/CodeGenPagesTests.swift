//
//  CodeGenPagesTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
import Woodcase

/// Code generation reads every page of a document: screens from the boards on all pages,
/// components resolved across pages, and names told apart across pages.
///
/// `codegen-two-pages.pen` has a `Library` page (component `Card`, screen `Home`) and a
/// `Screens` page (a second `Card`, a second `Home` that places the first page's `Card`, and
/// `Settings`, a themed board).
struct CodeGenPagesTests {
    private func fixture() throws -> PenDocument {
        let url = try #require(Bundle.module.url(forResource: "codegen-two-pages", withExtension: "pen", subdirectory: "Fixtures"))
        let document = try PenParser.parse(contentsOf: url)
        #expect(document.pages.count == 2)
        return document
    }

    // MARK: - Analyzers

    @Test("Components on every page are found, and a name two pages share is numbered")
    func componentsAcrossPages() throws {
        let components = try ComponentAnalyzer.analyze(fixture())
        #expect(components.map(\.id) == ["Crd01", "Crd02"])
        #expect(components.map(\.name) == ["Card", "Card2"])
    }

    @Test("Screens from the boards of every page are found, and a name two pages share is numbered")
    func screensAcrossPages() throws {
        let pages = try PageAnalyzer.analyze(fixture())
        #expect(pages.map(\.name) == ["Home", "Home2", "Settings"])
        #expect(pages.map(\.id) == ["Hom01", "Hom02", "Set01"])
    }

    @Test("Names are the same each time they are asked for")
    func namesAreStable() throws {
        let document = try fixture()
        #expect(PageAnalyzer.analyze(document) == PageAnalyzer.analyze(document))
        #expect(ComponentAnalyzer.analyze(document).map(\.name) == ComponentAnalyzer.analyze(document).map(\.name))
    }

    @Test("Theme context nodes on a later page are found")
    func themeContextNodesAcrossPages() throws {
        #expect(try ThemeAnalyzer.analyze(fixture()).contextNodes == ["Set01"])
    }

    @Test("The manifest lists the screens of every page")
    func manifestListsEveryPage() throws {
        let document = try fixture()
        let file = ManifestEmitter.emit(
            components: ComponentAnalyzer.analyze(document),
            pages: PageAnalyzer.analyze(document),
            theme: ThemeAnalyzer.analyze(document)
        )
        let manifest = try #require(try JSONSerialization.jsonObject(with: Data(file.content.utf8)) as? [String: Any])
        let pages = try #require(manifest["pages"] as? [[String: String]])
        #expect(pages.map { $0["path"] } == ["pages/Home", "pages/Home2", "pages/Settings"])
        let components = try #require(manifest["components"] as? [[String: Any]])
        #expect(components.count == 2)
    }

    // MARK: - Emitters

    private func react() throws -> [GeneratedFile] {
        TestFontRegistration.registerTestFonts()
        let document = try fixture()
        return ReactEmitter.emit(
            document: document,
            components: ComponentAnalyzer.analyze(document),
            pages: PageAnalyzer.analyze(document),
            theme: ThemeAnalyzer.analyze(document)
        ).files
    }

    private func swiftUI() throws -> [GeneratedFile] {
        let document = try fixture()
        return try SwiftUIEmitter.emit(
            document: document,
            components: ComponentAnalyzer.analyze(document),
            pages: PageAnalyzer.analyze(document),
            theme: ThemeAnalyzer.analyze(document)
        ).files
    }

    @Test("React writes every page's screens and components, and a screen imports a component from another page")
    func reactEmitsEveryPage() throws {
        let files = try react()
        let paths = files.map(\.path)
        for path in ["pages/Home.tsx", "pages/Home2.tsx", "pages/Settings.tsx", "components/Card.tsx", "components/Card2.tsx"] {
            #expect(paths.contains(path), "\(path)")
        }
        let second = try #require(files.first { $0.path == "pages/Home2.tsx" }).content
        #expect(second.contains("<Card"))
        #expect(second.contains("Cross-page"))
        #expect(second.contains("<Card2"))
    }

    @Test("SwiftUI writes every page's screens and components, and a screen places a component from another page")
    func swiftUIEmitsEveryPage() throws {
        let files = try swiftUI()
        let paths = files.map(\.path)
        for name in ["Home", "Home2", "Settings"] {
            #expect(paths.contains { $0.hasSuffix("/Pages/\(name).swift") }, "\(name)")
        }
        for name in ["Card", "Card2"] {
            #expect(paths.contains { $0.hasSuffix("/Components/\(name).swift") }, "\(name)")
        }
        let second = try #require(files.first { $0.path.hasSuffix("/Pages/Home2.swift") }).content
        #expect(second.contains("Card("))
        #expect(second.contains("Cross-page"))
        #expect(second.contains("Card2("))
    }

    // MARK: - Selection

    @Test("A root on a later page is a definition code generation can be asked for")
    func selectionReachesLaterPages() throws {
        let document = try fixture()
        for language in [CodeLanguage.react, .swiftUI] {
            let code = try CodeGeneration.code(for: ["Hom02", "Set01", "Crd02"], in: document, language: language)
            #expect(code.count == 3, "\(language)")
        }
        #expect(throws: CodeGenerationError.nodeNotFound(id: "nope")) {
            try CodeGeneration.code(for: ["nope"], in: document, language: .react)
        }
        #expect(throws: CodeGenerationError.notADefinition(id: "Stt01")) {
            try CodeGeneration.code(for: ["Stt01"], in: document, language: .react)
        }
    }

    // MARK: - Goldens

    @Test("React's pages and components over two pages match their golden")
    func reactGolden() throws {
        let files = try react()
            .filter { $0.path.hasPrefix("pages/") || $0.path.hasPrefix("components/") }
            .sorted { $0.path < $1.path }
        let content = files.map { "// MARK: \($0.path)\n\n\($0.content)" }.joined(separator: "\n")
        try GoldenFile.assert(content, name: "two-pages.tsx", subdirectory: "pages")
    }

    @Test("SwiftUI's pages and components over two pages match their golden")
    func swiftUIGolden() throws {
        let files = try swiftUI()
            .filter { $0.path.contains("/Pages/") || $0.path.contains("/Components/") }
        let content = files.map { "// MARK: \($0.path)\n\n\($0.content)" }.joined(separator: "\n")
        try GoldenFile.assert(content, name: "codegen-two-pages.swift", subdirectory: "swiftui")
    }

    // MARK: - No reader of only the first page

    @Test("Code generation's sources hold no first-page accessor")
    func sourcesReadNoFirstPage() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/Woodcase/CodeGen")
        let enumerator = try #require(FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil))
        var offenders: [String] = []
        for case let url as URL in enumerator where url.pathExtension == "swift" {
            if try String(contentsOf: url, encoding: .utf8).contains("firstPageChildren") {
                offenders.append(url.lastPathComponent)
            }
        }
        #expect(offenders.isEmpty, "\(offenders)")
    }
}
