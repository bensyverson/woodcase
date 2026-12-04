//
//  ReactTwoPagesWebViewTests.swift
//  WoodcaseTests
//

// macOS-only: `WebViewTestHarness` is built on SleepyHollow, which links AppKit and the
// Mac's system WebKit.
#if os(macOS)

    import CoreGraphics
    import Foundation
    import Testing
    @testable import Woodcase

    /// The React emitted for `codegen-two-pages.pen` compiles and runs: the harness page
    /// transpiles every component and screen the second page's `Home2` imports, including
    /// the `Card` that lives on the first page, and the load fails on any JavaScript error.
    @Suite("React two pages WebView", .tags(.webViewRegression), .hangGuard)
    @MainActor
    struct ReactTwoPagesWebViewTests {
        private nonisolated static let projectRoot = SwiftUIFixtures.directory
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()

        private let harness = WebViewTestHarness()

        @Test("A screen on the second page renders, with a component from the first page")
        func secondPageRenders() async throws {
            let page = try await Self.page(named: "Home2", size: CGSize(width: 320, height: 200))
            let image = try await harness.render(fileURL: page.url, viewportSize: page.size, allowingReadAccessTo: Self.projectRoot)
            #expect(image.width > 0)
        }

        /// Emits the document and writes the harness page for the screen `name`, off the
        /// main actor.
        @concurrent
        private nonisolated static func page(named name: String, size: CGSize) async throws -> WebViewTestPage {
            TestFontRegistration.registerTestFonts()
            let document = try SwiftUIFixtures.document("codegen-two-pages")
            let files = ReactEmitter.emit(
                document: document,
                components: ComponentAnalyzer.analyze(document),
                pages: PageAnalyzer.analyze(document),
                theme: ThemeAnalyzer.analyze(document)
            ).files
            let fixtures = SwiftUIFixtures.directory
            let html = ReactHarnessBuilder.buildHTML(
                from: files,
                componentName: name,
                viewportWidth: Int(size.width),
                viewportHeight: Int(size.height),
                jsRelativePath: "../js",
                imageRelativePath: "../images",
                fontRelativePath: "../../Fonts",
                fontDir: projectRoot.appendingPathComponent("Tests/WoodcaseTests/Fonts"),
                iconFontRelativePath: "../../../../Sources/Woodcase/IconFonts/Fonts",
                iconFontDir: projectRoot.appendingPathComponent("Sources/Woodcase/IconFonts/Fonts")
            )
            let tmpDir = fixtures.appendingPathComponent("tmp")
            try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
            let htmlURL = tmpDir.appendingPathComponent("two-pages-\(name).html")
            try html.write(to: htmlURL, atomically: true, encoding: .utf8)
            return WebViewTestPage(url: htmlURL, size: size)
        }
    }

#endif
