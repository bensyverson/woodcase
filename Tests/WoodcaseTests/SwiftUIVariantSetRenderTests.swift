//
//  SwiftUIVariantSetRenderTests.swift
//  WoodcaseTests
//

// macOS-only: it compiles the emitted SwiftUI with Xcode's toolchain and renders it.
#if os(macOS)

    import CoreGraphics
    import Foundation
    import Testing
    @testable import Woodcase

    /// Compiles `codegen-variant-sets.pen`'s views, renders each resting variant and each state
    /// the designer drew, and measures each render against Pen's export of that variant's
    /// frame (``SwiftUIVariantSetBatch``): `ButtonView().penControlState(.hovered)` against
    /// `btnRegularHover`, `ButtonView(size: .large)` against `btnLargeDefault`.
    @Suite("SwiftUI variant sets", .tags(.swiftUIRegression), .enabled(if: SwiftUIRenderBatch.toolchainAvailable))
    struct SwiftUIVariantSetRenderTests {
        /// Each board's MAE against Pen's export when recorded, and what the error is.
        ///
        /// The error is the text's antialiasing, which weighs more here than in
        /// ``SwiftUIStateRenderTests`` because Pen's exports of this fixture are 1x (each
        /// board is 120x40, not 240x80), so a glyph's edge is a larger share of the pixels;
        /// the boards with the most text per pixel score highest. The screen's mean is low
        /// because most of it is empty. Recorded 2026-12-04, Xcode 27.0, macOS 27.0, with
        /// Inter from `~/.woodcase/fonts` (`swift test --filter SwiftUIVariantSetRenderTests`).
        static let baselines: [String: (mae: Double, why: String)] = [
            "btnRegularDefault": (2.861, "text antialiasing at 1x"),
            "btnRegularHover": (2.485, "text antialiasing at 1x"),
            "btnRegularPressed": (3.719, "text antialiasing at 1x"),
            "btnLargeDefault": (1.839, "text antialiasing at 1x"),
            "btnLargeHover": (1.559, "text antialiasing at 1x"),
            "cardCompact": (1.071, "text antialiasing at 1x"),
            "cardDetailed": (1.733, "text antialiasing at 1x"),
            "badgeInfoAny": (2.257, "text antialiasing at 1x"),
            "badgeWarnS": (3.418, "text antialiasing at 1x"),
            "badgeWarnM": (4.236, "text antialiasing at 1x"),
            "setButton": (1.083, "text antialiasing at 1x"),
            "setCard": (0.757, "text antialiasing at 1x"),
            "screen": (0.417, "text antialiasing at 1x"),
        ]

        /// How far a board may drift past its baseline before it fails.
        static let tolerance = 0.5

        @Test("The variant sets compile at the default floor")
        func compiles() async throws {
            let outcome = try await SwiftUIVariantSetBatch.shared.value
            #expect(outcome.buildFailure == nil, "\(outcome.buildFailure ?? "")")
        }

        @Test("The variant sets compile at iOS 18 / macOS 15")
        func compilesAtTheLowerFloor() async throws {
            let outcome = try await SwiftUIVariantSetBatch.shared.value
            #expect(outcome.lowerFloorFailure == nil, "\(outcome.lowerFloorFailure ?? "")")
        }

        @Test("Each variant and state renders as Pen draws its frame", arguments: SwiftUIVariantSetBatch.boards)
        func variantMatchesPen(board: SwiftUIVariantSetBatch.Board) async throws {
            let outcome = try await SwiftUIVariantSetBatch.shared.value
            let renders = try #require(outcome.renders, "the batch did not render: \(outcome.buildFailure ?? "")")
            let swiftUI = try #require(PenSnapshotTestHelpers.loadFixtureImage(named: board.name, fixturesDir: renders))
            let reference = try #require(
                PenSnapshotTestHelpers.loadFixtureImage(named: board.referenceName, fixturesDir: SwiftUIFixtures.directory)
            )
            let mae = PenSnapshotTestHelpers.meanAbsoluteError(between: swiftUI, and: reference)
            let size = "\(swiftUI.width)x\(swiftUI.height) vs \(reference.width)x\(reference.height)"
            print("SwiftUI \(board.referenceName): MAE \(String(format: "%.3f", mae)) \(size)")
            #expect(swiftUI.width == reference.width && swiftUI.height == reference.height, "\(board.name): \(size)")

            let baseline = try #require(Self.baselines[board.name], "no baseline for \(board.name); measured \(mae)")
            let limit = baseline.mae + Self.tolerance
            #expect(mae <= limit, "\(board.name): SwiftUI MAE \(mae), limit \(limit); \(size)")
            await MAEReport.shared.record(id: "swiftui-\(board.referenceName)", mae: mae, limit: limit)
        }
    }

#endif
