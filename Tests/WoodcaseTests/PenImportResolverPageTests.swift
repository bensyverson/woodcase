//
//  PenImportResolverPageTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
import Woodcase

/// Where a merged library's components land in a multi-page file.
struct PenImportResolverPageTests {
    private func frame(_ id: String, reusable: Bool = false) -> PenNode {
        PenNode(
            id: id,
            common: PenNodeCommon(reusable: reusable ? true : nil),
            kind: .frame(PenNode.FrameData(width: .fixed(10), height: .fixed(10)))
        )
    }

    private func host() -> PenDocument {
        var host = PenDocument(imports: ["V": "lib.pen"], children: [frame("a1")])
        host.pages.append(PenPage(id: "pgTwo", name: "Two", children: [frame("b1")]))
        return host
    }

    private let libraries: [String: PenDocument] = [
        "lib.pen": PenDocument(children: [PenNode(
            id: "btn",
            common: PenNodeCommon(reusable: true),
            kind: .frame(PenNode.FrameData(width: .fixed(10), height: .fixed(10)))
        )]),
    ]

    @Test("By default the components land on the first page")
    func defaultsToFirstPage() {
        let resolved = PenImportResolver.resolve(host(), libraries: libraries)
        #expect(resolved.pages[0].children.map(\.id) == ["a1", "V:btn"])
        #expect(resolved.pages[1].children.map(\.id) == ["b1"])
    }

    @Test("A named page receives the components")
    func targetsNamedPage() {
        let resolved = PenImportResolver.resolve(host(), libraries: libraries, intoPage: "pgTwo")
        #expect(resolved.pages[0].children.map(\.id) == ["a1"])
        #expect(resolved.pages[1].children.map(\.id) == ["b1", "V:btn"])
    }

    @Test("A page the document does not hold falls back to the first page")
    func unknownPageFallsBack() {
        let resolved = PenImportResolver.resolve(host(), libraries: libraries, intoPage: "nope")
        #expect(resolved.pages[0].children.map(\.id) == ["a1", "V:btn"])
    }

    @Test("The resolver-closure overload takes the page too")
    func closureOverload() throws {
        let resolved = try PenImportResolver.resolve(host(), intoPage: "pgTwo") { [libraries] in libraries[$0] ?? PenDocument(children: []) }
        #expect(resolved.pages[1].children.map(\.id) == ["b1", "V:btn"])
    }
}
