//
//  ReactNestedOverrideParityProbeTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Review probe for H9SR4h: React and SwiftUI agree on whether an override into a nested
/// instance makes the instance a copy, and a copy keeps the override.
struct ReactNestedOverrideParityProbeTests {
    struct Case: Friendly, CustomTestStringConvertible {
        var name: String
        var ref: String
        var component: String
        var descendants: String
        var inlines: Bool
        var marker: String?

        var testDescription: String {
            name
        }
    }

    /// Cases both targets judge as Pen draws them.
    static let cases: [Case] = [
        Case(name: "two-level no-op", ref: "Pnl01", component: "Panel",
             descendants: ##"{"Inn01/Buy01/Lbl01":{"content":"Add"}}"##, inlines: false),
        Case(name: "no-op through a set", ref: "Shl01", component: "Shelf",
             descendants: ##"{"Tag01/LblLg":{"fill":"#18181B"}}"##, inlines: false),
        Case(name: "laid-out x through a set", ref: "Shl01", component: "Shelf",
             descendants: ##"{"Tag01/LblLg":{"x":3}}"##, inlines: false),
        Case(name: "no-op fill on an unforwarded node", ref: "Crd01", component: "Card",
             descendants: ##"{"Buy01/Nte01":{"fill":"#999999"}}"##, inlines: false),
        Case(name: "nested variant override", ref: "Shl01", component: "Shelf",
             descendants: ##"{"Tag01":{"variant":{"size":"small"}}}"##, inlines: true),
    ]

    /// A width written on a nested instance (a `ref`) resizes it, but `InstanceOverrides.isNoOp`
    /// reads a `ref`'s sizing as the layout default whatever it writes, so it is judged a no-op.
    static let widthOnInstance: [Case] = [
        Case(name: "width on a nested instance through an ID path", ref: "Pnl01", component: "Panel",
             descendants: ##"{"Inn01/Buy01":{"width":200}}"##, inlines: true),
        Case(name: "width on a direct nested instance", ref: "Crd01", component: "Card",
             descendants: ##"{"Buy01":{"width":200}}"##, inlines: true),
    ]

    /// React skips a key a forwarding prop names, so a property that prop does not carry is dropped.
    static let forwardedKeyExtras: [Case] = [
        Case(name: "uncarried fill through a set", ref: "Shl01", component: "Shelf",
             descendants: ##"{"Tag01/LblLg":{"fill":"#ABCDEF"}}"##, inlines: true, marker: "ABCDEF"),
    ]

    /// React's inlined copy applies only plain-id keys, so an ID path into a nested instance is lost.
    static let inlinedCopyPaths: [Case] = [
        Case(name: "real change two levels down", ref: "Pnl01", component: "Panel",
             descendants: ##"{"Inn01/Buy01/Nte01":{"content":"Zed"}}"##, inlines: true, marker: "Zed"),
        Case(name: "no-op beside a real change", ref: "Crd01", component: "Card",
             descendants: ##"{"Buy01/Lbl01":{"x":1},"Buy01/Nte01":{"content":"Q"}}"##, inlines: true, marker: "Q"),
    ]

    @Test("React and SwiftUI make the same call-or-copy decision", arguments: cases)
    func parity(_ testCase: Case) throws {
        try Self.check(testCase)
    }

    @Test(
        "A width on a nested instance is a real override in both targets",
        .disabled("Gdc3DU — isNoOp reads a ref's width/height as the default, dropping a nested instance's resize"),
        arguments: widthOnInstance
    )
    func widthOnANestedInstance(_ testCase: Case) throws {
        try Self.check(testCase)
    }

    @Test(
        "React keeps a property no forwarding prop carries on a key one names",
        .disabled("x681wR — React drops the uncarried properties of a forwarded ID-path key"),
        arguments: forwardedKeyExtras
    )
    func forwardedKeyExtra(_ testCase: Case) throws {
        try Self.check(testCase)
    }

    @Test(
        "React's inlined copy keeps an ID-path override into a nested instance",
        .disabled("PdMaTP — emitInlinedRef applies only plain-id keys, losing ID-path overrides"),
        arguments: inlinedCopyPaths
    )
    func inlinedCopyKeepsPaths(_ testCase: Case) throws {
        try Self.check(testCase)
    }

    private static func document(_ testCase: Case) throws -> PenDocument {
        let url = SwiftUIFixtures.directory.appendingPathComponent("codegen-forwarding-props.pen")
        var root = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        var pages = try #require(root["children"] as? [[String: Any]])
        var children = try #require(pages[0]["children"] as? [[String: Any]])
        var screen = children.removeLast()
        let descendants = try JSONSerialization.jsonObject(with: Data(testCase.descendants.utf8))
        screen["children"] = [["type": "ref", "id": "Probe1", "name": "Probe", "ref": testCase.ref, "descendants": descendants]]
        children.append(screen)
        pages[0]["children"] = children
        root["children"] = pages
        return try PenParser.parse(JSONSerialization.data(withJSONObject: root))
    }

    private static func check(_ testCase: Case) throws {
        let document = try document(testCase)
        let react = ReactEmitter.emit(
            document: document, components: ComponentAnalyzer.analyze(document),
            pages: PageAnalyzer.analyze(document), theme: ThemeAnalyzer.analyze(document)
        )
        let swiftUI = try SwiftUIEmitter.emit(
            document: document, components: ComponentAnalyzer.analyze(document),
            pages: PageAnalyzer.analyze(document), theme: ThemeAnalyzer.analyze(document)
        )
        let reactPage = try #require(react.files.first { $0.path.hasSuffix("pages/Screen.tsx") }).content
        let swiftPage = try #require(swiftUI.files.first { $0.path.hasSuffix("Pages/Screen.swift") }).content
        let reactInlines = reactPage.contains("Customized from: \(testCase.component)")
        let swiftInlines = swiftPage.contains("inlined from \(testCase.component)")
        #expect(reactInlines == swiftInlines, "React \(reactInlines) SwiftUI \(swiftInlines)\n\(reactPage)\n\(swiftPage)")
        #expect(reactInlines == testCase.inlines, "React\n\(reactPage)")
        #expect(swiftInlines == testCase.inlines, "SwiftUI\n\(swiftPage)")
        if let marker = testCase.marker {
            #expect(reactPage.contains(marker), "React drops the override\n\(reactPage)")
            #expect(swiftPage.contains(marker), "SwiftUI drops the override\n\(swiftPage)")
        }
    }
}
