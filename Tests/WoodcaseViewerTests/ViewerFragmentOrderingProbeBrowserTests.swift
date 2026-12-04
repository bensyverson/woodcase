//
//  ViewerFragmentOrderingProbeBrowserTests.swift
//  WoodcaseViewerTests
//

#if os(macOS)

    import Foundation
    import SleepyHollow
    import Testing
    import Woodcase
    @testable import WoodcaseViewer

    /// Responses for one fragment arriving oldest-first: the older one applies, and the
    /// newer must still replace it.
    @Suite(.serialized, .hangGuard)
    struct ViewerFragmentOrderingProbeBrowserTests {
        @MainActor
        @Test("A newer fragment response applies after an older one already did")
        func newerAppliesAfterOlder() async throws {
            let bench = try await ViewerPageTabsLiveBrowserTests.Bench()
            defer { Task { await bench.stop() } }
            _ = try await bench.host.boundedLoad(bench.url("/files/\(bench.fileID)?page=Home"))
            await bench.waitForLive()
            // Every /map response is held after the server answered; the test picks the order.
            _ = await bench.ask("""
            window.__held = [];
            const real = window.fetch.bind(window);
            window.fetch = async (input, init) => {
              const response = await real(input, init);
              if (!/\\/map(\\?|$)/.test(String(input))) return response;
              const text = await response.text();
              return new Promise((resolve) => {
                window.__held.push({ text, release: () => resolve(new Response(text, { status: response.status })) });
              });
            };
            return 'ok';
            """)
            func rewrite(_ marker: String) throws {
                try bench.rewrite([
                    ViewerPageTabsLiveTests.page("Home", "Home", [
                        ViewerPageTabsLiveTests.board("h1", x: 0), ViewerPageTabsLiveTests.board(marker, x: 100),
                    ]),
                    ViewerPageTabsLiveTests.pages[1],
                    ViewerPageTabsLiveTests.pages[2],
                ])
            }
            try rewrite("oldmark")
            await bench.waitFor(
                "the older map response to be held",
                "return window.__held.some((h) => h.text.includes('oldmark'));"
            )
            try rewrite("newmark")
            await bench.waitFor(
                "the newer map response to be held",
                "return window.__held.some((h) => h.text.includes('newmark'));"
            )
            // Oldest first: both are issued before either answers, so the older is fresh when it lands.
            _ = await bench.ask("""
            window.__held.sort((a, b) => a.text.includes('oldmark') ? -1 : 1);
            for (const held of window.__held) held.release();
            return 'ok';
            """)
            try? await Task.sleep(for: .milliseconds(800))
            #expect(await bench.ask("return String(document.getElementById('v-map').textContent.includes('newmark'));") == "true")
        }

        @MainActor
        @Test("An older 404 does not navigate while a newer request is still in flight")
        func olderNotFoundWhileNewerPending() async throws {
            let bench = try await ViewerPageTabsLiveBrowserTests.Bench()
            defer { Task { await bench.stop() } }
            _ = try await bench.host.boundedLoad(bench.url("/files/\(bench.fileID)?page=Home"))
            await bench.waitForLive()
            // The first /pages request answers 404 when released; the second is held too and
            // would answer 200: the page exists as of the newer request.
            _ = await bench.ask("""
            window.__alive = 1;
            window.__held = [];
            const real = window.fetch.bind(window);
            window.fetch = async (input, init) => {
              if (!String(input).includes('/pages')) return real(input, init);
              const number = window.__held.length;
              const response = await real(input, init);
              const text = await response.text();
              return new Promise((resolve) => {
                window.__held.push({
                  release: () => resolve(number === 0
                    ? new Response('gone', { status: 404 })
                    : new Response(text, { status: response.status })),
                });
              });
            };
            return 'ok';
            """)
            func rewrite(_ name: String) throws {
                try bench.rewrite([
                    ViewerPageTabsLiveTests.page("Home", name, [
                        ViewerPageTabsLiveTests.board("h1", x: 0), ViewerPageTabsLiveTests.board("h2", x: 100),
                    ]),
                    ViewerPageTabsLiveTests.pages[1],
                    ViewerPageTabsLiveTests.pages[2],
                ])
            }
            try rewrite("Older")
            await bench.waitFor("the first request to be held", "return window.__held.length === 1;")
            try rewrite("Newer")
            await bench.waitFor("the second request to be held", "return window.__held.length === 2;")
            _ = await bench.ask("window.__held[0].release(); return 'ok';")
            try? await Task.sleep(for: .milliseconds(800))
            #expect(await bench.ask("return String(window.__alive);") == "1", "an older 404 navigated away")
            _ = await bench.ask("window.__held[1].release(); return 'ok';")
            await bench.waitFor(
                "the newer response to apply",
                "return document.querySelector('#v-pages .v-pagetab').firstChild.textContent === 'Newer';"
            )
        }
    }

#endif
