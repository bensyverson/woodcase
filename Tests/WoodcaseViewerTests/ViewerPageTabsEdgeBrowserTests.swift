//
//  ViewerPageTabsEdgeBrowserTests.swift
//  WoodcaseViewerTests
//

#if os(macOS)

    import Foundation
    import SleepyHollow
    import Testing
    import Woodcase
    @testable import WoodcaseViewer

    /// Live page tabs at the edges: a lone empty page replaced, and tab focus across a refresh.
    @Suite(.serialized, .hangGuard)
    struct ViewerPageTabsEdgeBrowserTests {
        typealias Bench = ViewerPageTabsLiveBrowserTests.Bench
        typealias Fixture = ViewerPageTabsLiveTests

        @MainActor
        @Test("A single empty page replaced by another page with boards leaves the empty viewer")
        func singleEmptyPageReplaced() async throws {
            let bench = try await Bench(pages: [Fixture.page("Only", "Only", [])])
            defer { Task { await bench.stop() } }
            _ = try await bench.host.boundedLoad(bench.url("/files/\(bench.fileID)"))
            await bench.waitForLive()
            _ = await bench.ask("window.__alive = 1; return 'ok';")
            try bench.rewrite([Fixture.page("Other", "Other", [Fixture.board("o1", x: 0), Fixture.board("o2", x: 100)])])
            await bench.waitFor(
                "the viewer to leave the deleted empty page",
                "return !!document.getElementById('v-map') && window.__alive === undefined;",
                within: .seconds(10)
            )
        }

        @MainActor
        @Test("A focused page tab keeps focus across a change that leaves the tabs unchanged")
        func focusSurvivesSwap() async throws {
            let bench = try await Bench()
            defer { Task { await bench.stop() } }
            _ = try await bench.host.boundedLoad(bench.url("/files/\(bench.fileID)?page=Home"))
            await bench.waitForLive()
            _ = await bench.ask("document.querySelector('#v-pages [data-page=Parts]').focus(); document.getElementById('v-pages').__mark = 1; return 'ok';")
            // Edit inside Home without changing the board counts: the tabs are identical.
            try bench.rewrite([
                Fixture.page("Home", "Home", [Fixture.board("h1", x: 10), Fixture.board("h2", x: 100)]),
                Fixture.pages[1], Fixture.pages[2],
            ])
            try await Task.sleep(for: .seconds(6))
            #expect(await bench.ask("return String(document.getElementById('v-pages').__mark);") == "1")
            #expect(await bench.ask("return String(document.activeElement && document.activeElement.dataset.page);") == "Parts")
        }
    }

#endif
