//
//  ViewStateCanvasPageTests.swift
//  WoodcaseViewerTests
//

import Foundation
import Testing
@testable import WoodcaseViewer

/// The document page a map shows is part of the view, so it is part of the URL.
struct ViewStateCanvasPageTests {
    @Test("The page is written first, readably, and a first-page view writes nothing")
    func queryNamesThePage() {
        #expect(ViewState().query.isEmpty)
        #expect(ViewState(canvasPage: "Parts").query == "?page=Parts")
        #expect(ViewState(canvasPage: "a b", theme: ["Mode": "Dark"]).query == "?page=a%20b&theme=Mode%3ADark")
        #expect(ViewerLink.file("f1", state: ViewState(canvasPage: "Parts")) == "/files/f1?page=Parts")
    }

    @Test("A request's ?page= is read back into the state")
    func readsThePage() throws {
        let http = HTTPRequest(
            method: .get, path: "/files/f1", query: ["page": "Parts"], headers: [:], target: "/files/f1?page=Parts"
        )
        let context = ViewerFixtures.context(files: [], home: FileManager.default.temporaryDirectory)
        let request = ViewerRequest(http: http, parameters: [:], context: context)
        #expect(try ViewState.of(request).canvasPage == "Parts")
    }

    @Test("An artboard's link carries no page, because the artboard's id already says it")
    func artboardLinksOmitThePage() {
        let state = ViewState(canvasPage: "Parts")
        #expect(ViewerLink.file("f1", state: state) == "/files/f1?page=Parts")
        #expect(ViewerLink.artboard(file: "f1", artboard: "part1", state: state) == "/files/f1/artboards/part1")
        #expect(
            ViewerLink.artboard(file: "f1", artboard: "part1", state: state.selecting("n1"))
                == "/files/f1/artboards/part1?node=n1&tab=details"
        )
    }

    @Test("Selecting, pinning and showing a panel keep the page")
    func transitionsKeepThePage() {
        let state = ViewState(canvasPage: "Parts")
        #expect(state.selecting("n1").query == "?page=Parts&node=n1&tab=details")
        #expect(state.pinning("Mode", to: "Dark").query == "?page=Parts&theme=Mode%3ADark")
        #expect(state.showing(.activity).query == "?page=Parts")
    }
}
