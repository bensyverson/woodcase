//
//  SwiftUIPropFieldsTypecheckTests.swift
//  WoodcaseTests
//

// macOS-only: it type-checks the emitted SwiftUI with Xcode's toolchain.
#if os(macOS)

    import Foundation
    import Testing
    @testable import Woodcase

    /// `codegen-prop-fields.pen`'s emitted SwiftUI type-checks: the icon, root fill, text
    /// color and image-over-color props are declared, read in the body and passed by a page.
    @Suite("SwiftUI prop fields", .tags(.swiftUIRegression), .enabled(if: SwiftUIRenderBatch.toolchainAvailable))
    struct SwiftUIPropFieldsTypecheckTests {
        @Test("The prop-field fixture type-checks at the default floor")
        func typechecks() async throws {
            let root = TestOutputDirectory.url.appendingPathComponent("swiftui-prop-fields-\(UUID().uuidString.prefix(8))")
            let sources = root.appendingPathComponent("Sources")
            try FileManager.default.createDirectory(at: sources, withIntermediateDirectories: true)
            let result = try SwiftUIFixtures.emit("codegen-prop-fields")
            for file in result.files where file.path.hasSuffix(".swift") && file.path.hasPrefix("Sources/PenUI/") {
                let name = URL(fileURLWithPath: file.path).lastPathComponent
                try file.content.write(to: sources.appendingPathComponent(name), atomically: true, encoding: .utf8)
            }
            let shim = SwiftUIRenderBatch.bundleShim(at: root.appendingPathComponent("PenHarness.bundle"))
            try shim.write(to: sources.appendingPathComponent("BundleShim.swift"), atomically: true, encoding: .utf8)
            let files = try FileManager.default.contentsOfDirectory(atPath: sources.path)
                .filter { $0.hasSuffix(".swift") }.sorted()
                .map { sources.appendingPathComponent($0).path }

            let checked = try await SwiftUIRenderBatch.runAsync(
                SwiftUIRenderBatch.compile(floor: SwiftUIEmitter.Options().deploymentFloor)
                    + ["-typecheck", "-module-name", "PenUI"] + files,
                log: root.appendingPathComponent("typecheck.log")
            )
            #expect(checked.succeeded, "\(checked.output)")
        }
    }

#endif
