//
//  ReviewInstanceOverrideProbeTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Review probes for 4b4e723: an instance override a prop's key carries beside a property no
/// prop reads is kept by both targets, on a direct key and on a variants set's instance, and
/// React's warning names the key.
struct ReviewInstanceOverrideProbeTests {
    struct Case: Friendly, CustomTestStringConvertible {
        var name: String
        var ref: String
        var component: String
        var descendants: String
        var marker: String

        var testDescription: String {
            name
        }
    }

    static let besideAProp: [Case] = [
        Case(name: "direct text prop key with a font size", ref: "Btn01", component: "Button",
             descendants: ##"{"Lbl01":{"content":"Zap","fontSize":37}}"##, marker: "37"),
        Case(name: "direct text prop key with a fill no React prop reads", ref: "Btn01", component: "Button",
             descendants: ##"{"Lbl01":{"content":"Zap","fill":"#ABCDEF"}}"##, marker: "ABCDEF"),
        Case(name: "a set's instance: text prop key with a font size", ref: "Chp01", component: "Chip",
             descendants: ##"{"LblSm":{"content":"Zap","fontSize":37}}"##, marker: "37"),
        Case(name: "an ID path through a set with a font size", ref: "Shl01", component: "Shelf",
             descendants: ##"{"Tag01/LblLg":{"content":"Zap","fontSize":37}}"##, marker: "37"),
        Case(name: "a nested variant switch and a path into the new variant", ref: "Shl01", component: "Shelf",
             descendants: ##"{"Tag01":{"variant":{"size":"small"}},"Tag01/LblSm":{"content":"Zwq"}}"##, marker: "Zwq"),
    ]

    @Test("Neither target drops a property beside one a prop carries", arguments: besideAProp)
    func keptBesideAProp(_ testCase: Case) throws {
        let (react, swiftUI, _) = try Self.emit(testCase)
        #expect(react.contains(testCase.marker), "React drops it\n\(react)")
        #expect(swiftUI.contains(testCase.marker), "SwiftUI drops it\n\(swiftUI)")
    }

    @Test("React's inlining warning names a prop's key that also changes another property")
    func warningNamesTheKey() throws {
        let testCase = Self.besideAProp[0]
        let (_, _, diagnostics) = try Self.emit(testCase)
        let warning = try #require(diagnostics.first { $0.nodeID == "Probe1" && $0.message.contains("Inlined") })
        #expect(warning.message.contains("Lbl01"), "\(warning.message)")
    }

    private static func emit(_ testCase: Case) throws -> (String, String, [PenDiagnostic]) {
        let url = SwiftUIFixtures.directory.appendingPathComponent("codegen-forwarding-props.pen")
        var root = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        var pages = try #require(root["children"] as? [[String: Any]])
        var children = try #require(pages[0]["children"] as? [[String: Any]])
        var screen = children.removeLast()
        let descendants = try JSONSerialization.jsonObject(with: Data(testCase.descendants.utf8))
        var probe: [String: Any] = ["type": "ref", "id": "Probe1", "name": "Probe", "ref": testCase.ref, "descendants": descendants]
        if testCase.ref == "Chp01" {
            probe["variant"] = ["size": "small"]
        }
        screen["children"] = [probe]
        children.append(screen)
        pages[0]["children"] = children
        root["children"] = pages
        let document = try PenParser.parse(JSONSerialization.data(withJSONObject: root))
        let collector = PenDiagnosticCollector()
        let react = ReactEmitter.emit(
            document: document, components: ComponentAnalyzer.analyze(document),
            pages: PageAnalyzer.analyze(document), theme: ThemeAnalyzer.analyze(document), diagnostics: collector
        )
        let swiftUI = try SwiftUIEmitter.emit(
            document: document, components: ComponentAnalyzer.analyze(document),
            pages: PageAnalyzer.analyze(document), theme: ThemeAnalyzer.analyze(document)
        )
        let reactPage = try #require(react.files.first { $0.path.hasSuffix("pages/Screen.tsx") }).content
        let swiftPage = try #require(swiftUI.files.first { $0.path.hasSuffix("Pages/Screen.swift") }).content
        return (reactPage, swiftPage, collector.diagnostics)
    }
}
