//
//  ReactVariantSetWebViewTests.swift
//  WoodcaseTests
//

// macOS-only: `WebViewTestHarness` is built on SleepyHollow, which links AppKit and the
// Mac's system WebKit.
#if os(macOS)

    import CoreGraphics
    import Foundation
    import Testing
    @testable import Woodcase

    /// Renders `codegen-variant-sets.pen`'s React in a real WebKit page and measures it
    /// against Pen's own export of each board: every resting variant by the props that draw
    /// it, every drawn state with its pointer state forced on, the three sets as boards, and
    /// the page whose instances call them.
    ///
    /// A component is drawn by `<Button size="large" />`; a state by the same call with the
    /// state's pseudo-class dropped from `states.css`, so its rule applies at rest: the
    /// variant's own scoped rule, the one a pointer would trigger. Pen's exports are at 1x
    /// (`scripts/pen-resolved --export`); the harness captures at 2x, so a capture is brought
    /// down to the reference's density, as ``ReactRenderWebViewTests`` does.
    ///
    /// The limits follow the margin rule (`project/2026-09-26-mae-margin-rule.md`):
    /// `max(measured × 1.5, measured + 0.25)`, rounded up to a hundredth, from the figure noted
    /// beside each, measured on a 2x host (2026-12-05, `swift test --filter
    /// ReactVariantSetWebViewTests`, two identical runs). They replace provisional limits taken
    /// from 1x proxies that never passed, so the rule's "never loosen" does not hold them. The
    /// badges score highest: at 56–80 × 24 a few pixels of glyph antialiasing move the mean.
    @Suite("React variant set WebView", .tags(.webViewRegression), .hangGuard)
    @MainActor
    struct ReactVariantSetWebViewTests {
        /// How a case is drawn.
        enum Subject: Friendly {
            /// The set's component, called with `props`, with the pointer state `forcing` on.
            case component(name: String, props: [String: String], forcing: StateTrigger?)
            /// A top-level board of the fixture as a page: a set's own frame, or `screen`.
            case board(id: String)
        }

        /// One drawing and the Pen export it is held to.
        struct Case: Friendly, CustomTestStringConvertible {
            /// The export's id: `codegen-variant-sets-<id>.png`.
            let id: String
            /// What is drawn.
            let subject: Subject
            /// The export's width in points, which says the export's density.
            let width: Double
            /// The largest MAE against Pen's export.
            let maeLimit: Double

            var testDescription: String {
                id
            }
        }

        nonisolated static let cases: [Case] = [
            Case(id: "btnRegularDefault", subject: .component(name: "Button", props: [:], forcing: nil), width: 120, maeLimit: 2.65), // 1.762
            Case(id: "btnRegularHover", subject: .component(name: "Button", props: [:], forcing: .hover), width: 120, maeLimit: 2.33), // 1.553
            Case(id: "btnRegularPressed", subject: .component(name: "Button", props: [:], forcing: .pressed), width: 120, maeLimit: 3.37), // 2.242
            Case(id: "btnLargeDefault", subject: .component(name: "Button", props: ["size": "large"], forcing: nil), width: 160, maeLimit: 1.58), // 1.050
            Case(id: "btnLargeHover", subject: .component(name: "Button", props: ["size": "large"], forcing: .hover), width: 160, maeLimit: 1.48), // 0.986
            Case(id: "cardCompact", subject: .component(name: "InfoCard", props: [:], forcing: nil), width: 200, maeLimit: 2.09), // 1.393
            Case(id: "cardDetailed", subject: .component(name: "InfoCard", props: ["density": "detailed"], forcing: nil), width: 200, maeLimit: 2.34), // 1.558
            Case(id: "badgeInfoAny", subject: .component(name: "Badge", props: ["tone": "info"], forcing: nil), width: 60, maeLimit: 4.09), // 2.725
            Case(id: "badgeWarnS", subject: .component(name: "Badge", props: ["tone": "warn", "size": "s"], forcing: nil), width: 56, maeLimit: 4.56), // 3.034
            Case(id: "badgeWarnM", subject: .component(name: "Badge", props: ["tone": "warn", "size": "m"], forcing: nil), width: 80, maeLimit: 6.43), // 4.284
            Case(id: "setButton", subject: .board(id: "setButton"), width: 776, maeLimit: 1.96), // 1.303
            Case(id: "setCard", subject: .board(id: "setCard"), width: 448, maeLimit: 2.46), // 1.640
            Case(id: "setBadge", subject: .board(id: "setBadge"), width: 356, maeLimit: 2.18), // 1.449
            Case(id: "screen", subject: .board(id: "screen"), width: 480, maeLimit: 0.83), // 0.550
        ]

        private nonisolated static let fixtureName = "codegen-variant-sets"
        private nonisolated static let fixturesDir = SwiftUIFixtures.directory
        private nonisolated static let projectRoot = fixturesDir
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        private nonisolated static let fontDir = projectRoot.appendingPathComponent("Tests/WoodcaseTests/Fonts")
        private nonisolated static let captureScale = 2

        private let harness = WebViewTestHarness()

        @Test("Each resting variant, drawn state and board draws as Pen draws it", arguments: cases)
        func matchesPen(testCase: Case) async throws {
            TestFontRegistration.registerTestFonts()
            let reference = try #require(PenSnapshotTestHelpers.loadFixtureImage(
                named: "\(Self.fixtureName)-\(testCase.id)", fixturesDir: Self.fixturesDir
            ))
            let scale = max(1, Int((Double(reference.width) / testCase.width).rounded()))
            let page = try await Self.page(testCase, size: CGSize(width: reference.width / scale, height: reference.height / scale))
            let capture = try await harness.render(fileURL: page.url, viewportSize: page.size, allowingReadAccessTo: Self.projectRoot)
            let image: CGImage = if scale == Self.captureScale {
                capture
            } else {
                try #require(Self.resampled(capture, width: reference.width, height: reference.height))
            }
            let mae = await PenSnapshotTestHelpers.concurrentMeanAbsoluteError(between: image, and: reference)
            print("React variant set \(testCase.id): MAE \(String(format: "%.3f", mae)) (\(image.width)x\(image.height) vs \(reference.width)x\(reference.height))")
            #expect(mae <= testCase.maeLimit, "\(testCase.id): MAE \(mae), limit \(testCase.maeLimit)")
            await MAEReport.shared.record(id: "react-variant-set-\(testCase.id)", mae: mae, limit: testCase.maeLimit)
        }

        // MARK: - Pipeline

        /// Emits the fixture, forces the state, and writes the HTML page beside the fixtures.
        @concurrent
        private nonisolated static func page(_ testCase: Case, size: CGSize) async throws -> WebViewTestPage {
            let document = try SwiftUIFixtures.document(fixtureName)
            let components = ComponentAnalyzer.analyze(document)
            let theme = ThemeAnalyzer.analyze(document)
            let name: String
            let props: [String: String]
            var files: [GeneratedFile]
            switch testCase.subject {
            case let .component(componentName, componentProps, forcing):
                name = componentName
                props = componentProps
                files = ReactEmitter.emit(document: document, components: components, theme: theme).files
                if let forcing, let index = files.firstIndex(where: { $0.path == "states.css" }) {
                    files[index] = GeneratedFile(
                        path: "states.css", content: forced(files[index].content, forcing)
                    )
                }
            case let .board(id):
                let root = try #require(document.allPageChildren.first { $0.id == id }, "no board \(id)")
                let pages = id == "screen"
                    ? PageAnalyzer.analyze(document).filter { $0.id == id }
                    : PageAnalyzer.pages(drawnFrom: [root], componentNames: Set(components.map(\.name)))
                let page = try #require(pages.first, "no page for \(id)")
                name = page.name
                props = [:]
                files = ReactEmitter.emit(document: document, components: components, pages: [page], theme: theme).files
            }
            let html = ReactHarnessBuilder.buildHTML(
                from: files,
                componentName: name,
                props: props,
                viewportWidth: Int(size.width),
                viewportHeight: Int(size.height),
                jsRelativePath: "../js",
                imageRelativePath: "../images",
                fontRelativePath: "../../Fonts",
                fontDir: fontDir
            )
            let tmpDir = fixturesDir.appendingPathComponent("tmp")
            try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
            let htmlURL = tmpDir.appendingPathComponent("variant-set-\(testCase.id).html")
            try html.write(to: htmlURL, atomically: true, encoding: .utf8)
            return WebViewTestPage(url: htmlURL, size: size)
        }

        /// `css` with the pseudo-class of `trigger` dropped from every selector, so the rules a
        /// pointer would trigger apply at rest.
        private nonisolated static func forced(_ css: String, _ trigger: StateTrigger) -> String {
            let pseudo = switch trigger {
            case .hover: ":hover"
            case .pressed: ":active"
            case .disabled: ":disabled"
            case .focused: ":focus-visible"
            case .attribute: ""
            }
            return pseudo.isEmpty ? css : css.replacingOccurrences(of: pseudo, with: "")
        }

        /// `image` drawn at `width` × `height` pixels with high-quality interpolation: a 2x
        /// capture brought down to a 1x reference's density.
        private nonisolated static func resampled(_ image: CGImage, width: Int, height: Int) -> CGImage? {
            guard width > 0, height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let context = CGContext(
                      data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  )
            else { return nil }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return context.makeImage()
        }
    }

#endif
