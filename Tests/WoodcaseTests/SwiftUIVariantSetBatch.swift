//
//  SwiftUIVariantSetBatch.swift
//  WoodcaseTests
//

// macOS-only: it shells out to Xcode's toolchain, and the harness links SwiftUI.
#if os(macOS)

    import Foundation
    import Testing
    @testable import Woodcase

    /// One compile and one render of `codegen-variant-sets.pen` as the SwiftUI emitter writes
    /// it: each resting variant bare, each drawn state pinned the way a caller pins it
    /// (`.penControlState(.hovered)`), the sets laid out as Pen lays out a set node, and the
    /// screen of instances — built by one `xcrun swiftc -Onone` child at the default floor
    /// and type-checked at iOS 18 / macOS 15 beside it, as ``SwiftUIStateBatch`` does for
    /// `codegen-states.pen`.
    enum SwiftUIVariantSetBatch {
        /// One board: the call that draws it and Pen's export it is measured against.
        struct Board: Friendly, CustomTestStringConvertible {
            /// The id of the node Pen exported, which names the render and the reference's
            /// suffix.
            var name: String
            /// The Swift expression that draws it.
            var view: String

            var testDescription: String {
                name
            }

            /// Pen's export of the node, without `.png`.
            var referenceName: String {
                "codegen-variant-sets-\(name)"
            }
        }

        /// Every board Pen exported, but the badge set's: its export draws the variant no
        /// request reaches (`badgeInfoM`), which the view leaves out.
        static let boards: [Board] = [
            Board(name: "btnRegularDefault", view: "ButtonView()"),
            Board(name: "btnRegularHover", view: "ButtonView().penControlState(.hovered)"),
            Board(name: "btnRegularPressed", view: "ButtonView().penControlState(.pressed)"),
            Board(name: "btnLargeDefault", view: "ButtonView(size: .large)"),
            Board(name: "btnLargeHover", view: "ButtonView(size: .large).penControlState(.hovered)"),
            Board(name: "cardCompact", view: "InfoCard()"),
            Board(name: "cardDetailed", view: "InfoCard(density: .detailed)"),
            Board(name: "badgeInfoAny", view: "Badge()"),
            Board(name: "badgeWarnS", view: "Badge(tone: .warn)"),
            Board(name: "badgeWarnM", view: "Badge(size: .m, tone: .warn)"),
            Board(name: "setButton", view: """
            HStack(alignment: .top, spacing: 16) {
                ButtonView().frame(width: 120, height: 40)
                ButtonView().penControlState(.hovered).frame(width: 120, height: 40)
                ButtonView().penControlState(.pressed).frame(width: 120, height: 40)
                ButtonView(size: .large).frame(width: 160, height: 56)
                ButtonView(size: .large).penControlState(.hovered).frame(width: 160, height: 56)
            }.padding(16).fixedSize()
            """),
            Board(name: "setCard", view: """
            HStack(alignment: .top, spacing: 16) {
                InfoCard().frame(width: 200, height: 48)
                InfoCard(density: .detailed).frame(width: 200, height: 72)
            }.padding(16).fixedSize()
            """),
            // Pen exports the frame with the instances that overflow it.
            Board(name: "screen", view: "Screen().frame(width: 480, height: 620, alignment: .top)"),
        ]

        /// What the batch produced.
        struct Outcome {
            /// Where the harness wrote `<board>.png`, when the build and the render ran.
            var renders: URL?
            /// The build's or the harness run's failure output, if either failed.
            var buildFailure: String?
            /// The lower floor's type-check failure output, if it failed.
            var lowerFloorFailure: String?
        }

        /// Pixels per point of Pen's exports of this fixture.
        static let scale = 1

        /// The batch, built on first use and shared by every test in the process.
        static let shared: Task<Outcome, Error> = Task { try await run() }

        private static func run() async throws -> Outcome {
            let root = TestOutputDirectory.url.appendingPathComponent("swiftui-variant-sets-\(UUID().uuidString.prefix(8))")
            let sources = root.appendingPathComponent("Sources")
            let renders = root.appendingPathComponent("renders")
            for directory in [sources, renders] {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            }
            let result = try SwiftUIFixtures.emit("codegen-variant-sets")
            // The library's files only: the catalog executable's main.swift would be a second
            // top-level main beside the harness's.
            for file in result.files where file.path.hasSuffix(".swift") && file.path.hasPrefix("Sources/PenUI/") {
                let name = URL(fileURLWithPath: file.path).lastPathComponent
                try file.content.write(to: sources.appendingPathComponent(name), atomically: true, encoding: .utf8)
            }
            let entries = boards.map { "        (\"\($0.name)\", \(scale), AnyView(\($0.view)))," }
            // The package's resources: none, but the support files read `Bundle.module`.
            let bundle = root.appendingPathComponent("PenHarness.bundle")
            try FileManager.default.createDirectory(at: bundle, withIntermediateDirectories: true)
            let listing = """
            import SwiftUI

            \(SwiftUIRenderBatch.bundleShim(at: bundle))
            @MainActor func renderBoards() -> [(name: String, scale: CGFloat, view: AnyView)] {
                [
            \(entries.joined(separator: "\n"))
                ]
            }

            """
            try listing.write(to: sources.appendingPathComponent("Boards.swift"), atomically: true, encoding: .utf8)
            let harness = SwiftUIFixtures.directory.appendingPathComponent("swiftui-harness/main.swift")
            try FileManager.default.copyItem(at: harness, to: sources.appendingPathComponent("main.swift"))

            let files = try FileManager.default.contentsOfDirectory(atPath: sources.path)
                .filter { $0.hasSuffix(".swift") }.sorted()
                .map { sources.appendingPathComponent($0).path }
            let binary = root.appendingPathComponent("harness").path
            async let build = SwiftUIRenderBatch.runAsync(
                SwiftUIRenderBatch.compile(floor: SwiftUIEmitter.Options().deploymentFloor)
                    + ["-Onone", "-module-name", "PenHarness", "-o", binary] + files,
                log: root.appendingPathComponent("build.log")
            )
            async let check = SwiftUIRenderBatch.runAsync(
                SwiftUIRenderBatch.compile(floor: .iOS18) + ["-typecheck", "-module-name", "PenHarness"] + files,
                log: root.appendingPathComponent("typecheck.log")
            )
            let (built, checked) = try await (build, check)
            let lowerFloorFailure = checked.succeeded ? nil : checked.output
            guard built.succeeded else { return Outcome(buildFailure: built.output, lowerFloorFailure: lowerFloorFailure) }
            let rendered = try await SwiftUIRenderBatch.runAsync(
                [binary, renders.path, SwiftUIRenderBatch.testFonts.path],
                log: root.appendingPathComponent("render.log")
            )
            guard rendered.succeeded else {
                return Outcome(
                    buildFailure: rendered.status.map { "the harness exited \($0):\n\(rendered.output)" } ?? rendered.output,
                    lowerFloorFailure: lowerFloorFailure
                )
            }
            return Outcome(renders: renders, lowerFloorFailure: lowerFloorFailure)
        }
    }

#endif
