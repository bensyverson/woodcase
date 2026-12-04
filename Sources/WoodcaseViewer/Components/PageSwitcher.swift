//
//  PageSwitcher.swift
//  WoodcaseViewer
//

import Elementary
import Woodcase

/// The tabs that list a multi-page file's document pages and switch between them.
///
/// Every tab is a plain link to the page's map (`/files/{file}?page={id}`), so the
/// switcher works with the script off and a URL names the page being looked at. It
/// draws nothing for a file of one page, which is what keeps that file looking exactly
/// as it did before pages were listed.
public struct PageSwitcher: HTML {
    /// One tab: a page and how many artboards it holds.
    public struct Entry: Friendly, Identifiable {
        /// Creates an entry.
        ///
        /// - Parameters:
        ///   - page: The document page.
        ///   - boards: How many artboards it holds.
        public init(page: CanvasPage, boards: Int) {
            self.page = page
            self.boards = boards
        }

        /// The document page.
        public let page: CanvasPage

        /// How many artboards it holds.
        public let boards: Int

        public var id: String {
            page.id
        }
    }

    /// Creates a switcher.
    ///
    /// - Parameters:
    ///   - file: The file's id.
    ///   - entries: Every page of the file, in order.
    ///   - current: The id of the page being shown.
    ///   - state: The view state a switch carries over: the theme and follow, not the
    ///     selection, which names a node on the page being left.
    public init(file: String, entries: [Entry], current: String, state: ViewState = ViewState()) {
        self.file = file
        self.entries = entries
        self.current = current
        self.state = state
    }

    /// The switcher for a prepared document.
    ///
    /// A file of one page still gets one, because it names the page on show (see
    /// ``PageSlot``) even though it draws no tabs; ``hasTabs`` says which.
    ///
    /// - Parameters:
    ///   - prepared: The prepared document.
    ///   - file: The file's id.
    ///   - current: The id of the page being shown.
    ///   - state: The view state a switch carries over.
    /// - Returns: The switcher.
    public static func of(
        _ prepared: PreparedDocument, file: String, current: String, state: ViewState
    ) -> PageSwitcher {
        PageSwitcher(
            file: file,
            entries: prepared.canvasPages.map { Entry(page: $0, boards: prepared.artboards(onPage: $0.id).count) },
            current: current,
            state: state
        )
    }

    /// Whether there is more than one page, which is what draws the tabs.
    public var hasTabs: Bool {
        entries.count > 1
    }

    /// The file's id.
    public let file: String

    /// Every page of the file, in order.
    public let entries: [Entry]

    /// The id of the page being shown.
    public let current: String

    /// The view state a switch carries over.
    public let state: ViewState

    /// Where a tab goes: the page's map, under the same theme and follow.
    func href(_ entry: Entry) -> String {
        ViewerLink.file(file, state: ViewState(
            canvasPage: entry.page.id, theme: state.theme, follow: state.follow
        ))
    }

    public var body: some HTML {
        if hasTabs {
            nav(.class("v-pagetabs"), .custom(name: "aria-label", value: "Pages")) {
                for entry in entries {
                    a(
                        .class("v-pagetab"),
                        .href(href(entry)),
                        .data("page", value: entry.page.id),
                        .title("\(entry.page.label) · \(entry.boards) \(entry.boards == 1 ? "artboard" : "artboards")")
                    ) {
                        entry.page.label
                        span(.class("v-pagetab-count")) { String(entry.boards) }
                    }
                    .attributes(.class("is-current"), when: entry.page.id == current)
                    .attributes(.custom(name: "aria-current", value: "page"), when: entry.page.id == current)
                }
            }
        }
    }
}
