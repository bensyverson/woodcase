//
//  ViewerPageTabsLiveBrowserTests.swift
//  WoodcaseViewerTests
//

#if os(macOS)

    import Foundation
    import SleepyHollow
    import Testing
    import Woodcase
    @testable import WoodcaseViewer

    /// The page tabs and the empty-page wait, driven by real writes reaching a real page.
    @Suite(.serialized, .hangGuard)
    struct ViewerPageTabsLiveBrowserTests {
        @MainActor
        struct Bench {
            let scratch: URL
            let file: URL
            let server: ViewerServer
            let host: PageHost
            let port: UInt16

            init(pages: [String] = ViewerPageTabsLiveTests.pages) async throws {
                scratch = try ViewerFixtures.scratch()
                file = scratch.appendingPathComponent("tabs.pen")
                try ViewerPageTabsLiveTests.document(pages).write(to: file)
                server = ViewerServer(pages: { _ in ViewerPages.routes() })
                port = try await server.start(files: [file], port: 0, log: ActivityLog(home: scratch))
                host = PageHost(options: LoadOptions(
                    size: ViewportSize(width: 1440, height: 900), wait: .load, budget: 20
                ))
            }

            var fileID: String {
                ViewerFile(url: file).id
            }

            func url(_ path: String) -> URL {
                URL(string: "http://localhost:\(port)\(path)")!
            }

            func ask(_ body: String) async -> String {
                guard let json = try? await host.boundedEvaluate(body, in: .page) else { return "" }
                guard let decoded = try? JSONSerialization.jsonObject(
                    with: Data(json.utf8), options: [.fragmentsAllowed]
                ) as? String else { return json }
                return decoded
            }

            func waitFor(_ description: Comment, _ body: String, within bound: Duration = .seconds(30)) async {
                let deadline = ContinuousClock.now + bound
                while ContinuousClock.now < deadline {
                    if await ask(body) == "true" {
                        return
                    }
                    try? await Task.sleep(for: .milliseconds(100))
                }
                Issue.record("timed out waiting for \(description)")
            }

            func waitForLive() async {
                await waitFor(
                    "the event stream to connect",
                    "return document.getElementById('v-live').dataset.state === 'live';"
                )
            }

            func rewrite(_ pages: [String]) throws {
                try ViewerPageTabsLiveTests.document(pages).write(to: file, options: .atomic)
            }

            func stop() async {
                await server.stop()
                try? FileManager.default.removeItem(at: scratch)
            }
        }

        static let tabLabels = """
        return Array.from(document.querySelectorAll('#v-pages .v-pagetab')).map(
          (a) => a.firstChild.textContent).join('|');
        """

        @MainActor
        @Test("Tabs follow a rename, a reorder and an added page without a reload")
        func tabsFollowLive() async throws {
            let bench = try await Bench()
            defer { Task { await bench.stop() } }
            _ = try await bench.host.boundedLoad(bench.url("/files/\(bench.fileID)?page=Home"))
            await bench.waitForLive()
            _ = await bench.ask("window.__alive = 1; return 'ok';")
            #expect(await bench.ask(Self.tabLabels) == "Home|Parts|Empty")

            try bench.rewrite([
                ViewerPageTabsLiveTests.page("Parts", "Components", [
                    ViewerPageTabsLiveTests.board("p1", x: 0), ViewerPageTabsLiveTests.board("p2", x: 100),
                ]),
                ViewerPageTabsLiveTests.pages[0],
                ViewerPageTabsLiveTests.page("New", "Brand new", []),
            ])
            await bench.waitFor("the tabs to follow the document", """
            return Array.from(document.querySelectorAll('#v-pages .v-pagetab')).map(
              (a) => a.firstChild.textContent).join('|') === 'Components|Home|Brand new';
            """)
            #expect(await bench.ask("return String(window.__alive);") == "1")
            #expect(await bench.ask(
                "return document.querySelector('#v-pages .is-current').dataset.page;"
            ) == "Home")
        }

        @MainActor
        @Test("Deleting the page on show sends the viewer to the file's map")
        func deletedShownPage() async throws {
            let bench = try await Bench()
            defer { Task { await bench.stop() } }
            _ = try await bench.host.boundedLoad(bench.url("/files/\(bench.fileID)?page=Parts"))
            await bench.waitForLive()

            try bench.rewrite([ViewerPageTabsLiveTests.pages[0], ViewerPageTabsLiveTests.pages[2]])
            await bench.waitFor(
                "the viewer to leave the deleted page",
                "return !location.search.includes('page=Parts') && !!document.getElementById('v-map');"
            )
            #expect(await bench.ask("return document.getElementById('v-map').textContent.includes('h1');") == "true")
        }

        @MainActor
        @Test("A viewer on an empty page stays put for another page's edit and reloads when its own page fills")
        func emptyPageWaitsForItsOwnPage() async throws {
            let bench = try await Bench()
            defer { Task { await bench.stop() } }
            _ = try await bench.host.boundedLoad(bench.url("/files/\(bench.fileID)?page=Empty"))
            await bench.waitForLive()
            _ = await bench.ask("window.__alive = 1; return 'ok';")

            // Another page gains a board: the tabs' count moves, the page does not reload.
            try bench.rewrite([
                ViewerPageTabsLiveTests.page("Home", "Home", [
                    ViewerPageTabsLiveTests.board("h1", x: 0), ViewerPageTabsLiveTests.board("h2", x: 100),
                    ViewerPageTabsLiveTests.board("h3", x: 200),
                ]),
                ViewerPageTabsLiveTests.pages[1],
                ViewerPageTabsLiveTests.pages[2],
            ])
            await bench.waitFor(
                "the Home tab's count to move",
                "return document.querySelector('#v-pages [data-page=Home] .v-pagetab-count').textContent === '3';"
            )
            #expect(await bench.ask("return String(window.__alive);") == "1")

            try bench.rewrite([
                ViewerPageTabsLiveTests.page("Home", "Home", [ViewerPageTabsLiveTests.board("h1", x: 0)]),
                ViewerPageTabsLiveTests.pages[1],
                ViewerPageTabsLiveTests.page("Empty", "Empty", [
                    ViewerPageTabsLiveTests.board("e1", x: 0), ViewerPageTabsLiveTests.board("e2", x: 100),
                ]),
            ])
            await bench.waitFor(
                "the empty page to reload into its map",
                "return !!document.getElementById('v-map') && window.__alive === undefined;"
            )
        }

        @MainActor
        @Test("A tabs response that lands after a newer one cannot overwrite it")
        func outOfOrderTabsResponses() async throws {
            let bench = try await Bench()
            defer { Task { await bench.stop() } }
            _ = try await bench.host.boundedLoad(bench.url("/files/\(bench.fileID)?page=Home"))
            await bench.waitForLive()
            // Hold every /pages response after the server has answered, so the test, not
            // the network, decides the order they arrive in.
            _ = await bench.ask("""
            window.__held = [];
            const real = window.fetch.bind(window);
            window.fetch = async (input, init) => {
              const response = await real(input, init);
              if (!String(input).includes('/pages')) return response;
              const text = await response.text();
              return new Promise((resolve) => {
                window.__held.push({ text, release: () => resolve(new Response(text, { status: response.status })) });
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
            await bench.waitFor(
                "the older tabs response to be held",
                "return window.__held.some((h) => h.text.includes('Older'));"
            )
            try rewrite("Newer")
            await bench.waitFor(
                "the newer tabs response to be held",
                "return window.__held.some((h) => h.text.includes('Newer'));"
            )
            // Newest first, oldest last: the order a slow network can produce.
            _ = await bench.ask("""
            for (const held of [...window.__held].reverse()) held.release();
            return 'ok';
            """)
            try? await Task.sleep(for: .milliseconds(500))
            #expect(await bench.ask(Self.tabLabels) == "Newer|Parts|Empty")
        }

        @MainActor
        @Test("A newer tabs request that fails does not discard an older good response")
        func failedNewerRequestKeepsOlderResponse() async throws {
            let bench = try await Bench()
            defer { Task { await bench.stop() } }
            _ = try await bench.host.boundedLoad(bench.url("/files/\(bench.fileID)?page=Home"))
            await bench.waitForLive()
            // The first /pages response is held; every later one fails as a network error.
            _ = await bench.ask("""
            window.__calls = 0;
            window.__held = [];
            const real = window.fetch.bind(window);
            window.fetch = async (input, init) => {
              if (!String(input).includes('/pages')) return real(input, init);
              window.__calls += 1;
              if (window.__calls > 1) throw new TypeError('offline');
              const response = await real(input, init);
              const text = await response.text();
              return new Promise((resolve) => {
                window.__held.push({ text, release: () => resolve(new Response(text, { status: response.status })) });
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
            await bench.waitFor(
                "the older tabs response to be held",
                "return window.__held.some((h) => h.text.includes('Older'));"
            )
            try rewrite("Newer")
            await bench.waitFor("the newer request to fail", "return window.__calls >= 2;")
            try? await Task.sleep(for: .milliseconds(300))
            _ = await bench.ask("window.__held[0].release(); return 'ok';")
            await bench.waitFor(
                "the older, good response to apply",
                "return document.querySelector('#v-pages .v-pagetab').firstChild.textContent === 'Older';"
            )
        }

        @MainActor
        @Test("A superseded 404 does not send the viewer away from the page")
        func supersededNotFoundStays() async throws {
            let bench = try await Bench()
            defer { Task { await bench.stop() } }
            _ = try await bench.host.boundedLoad(bench.url("/files/\(bench.fileID)?page=Home"))
            await bench.waitForLive()
            _ = await bench.ask("""
            window.__alive = 1;
            window.__calls = 0;
            window.__held = [];
            const real = window.fetch.bind(window);
            window.fetch = async (input, init) => {
              if (!String(input).includes('/pages')) return real(input, init);
              window.__calls += 1;
              if (window.__calls > 1) return real(input, init);
              return new Promise((resolve) => {
                window.__held.push({ release: () => resolve(new Response('gone', { status: 404 })) });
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
            await bench.waitFor(
                "the newer response to apply",
                "return document.querySelector('#v-pages .v-pagetab').firstChild.textContent === 'Newer';"
            )
            _ = await bench.ask("window.__held[0].release(); return 'ok';")
            try? await Task.sleep(for: .milliseconds(800))
            #expect(await bench.ask("return String(window.__alive);") == "1")
        }
    }

#endif
