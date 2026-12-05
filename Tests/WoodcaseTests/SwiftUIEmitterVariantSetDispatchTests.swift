//
//  SwiftUIEmitterVariantSetDispatchTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// The corners of a variants set's dispatch and props in emitted SwiftUI, over small inline
/// documents: where Pen's fallback to the first variant must be written, and where the
/// variants of a set default a prop differently.
struct SwiftUIEmitterVariantSetDispatchTests {
    private func emitted(_ json: String) throws -> (files: [String: String], diagnostics: [PenDiagnostic]) {
        let collector = PenDiagnosticCollector()
        let document = try PenParser.parse(Data(json.utf8))
        let result = try SwiftUIEmitter.emit(
            document: document, components: ComponentAnalyzer.analyze(document), pages: PageAnalyzer.analyze(document),
            theme: ThemeAnalyzer.analyze(document), diagnostics: collector
        )
        var files: [String: String] = [:]
        for file in result.files where file.path.contains("/Components/") || file.path.contains("/Pages/") {
            files[URL(fileURLWithPath: file.path).deletingPathExtension().lastPathComponent] = file.content
        }
        return (files, collector.diagnostics)
    }

    private func variant(_ id: String, _ asks: String, text: String) -> String {
        """
        {"type":"frame","id":"\(id)","name":"\(id)","reusable":\(asks),"width":50,"height":20,"children":[
         {"type":"text","id":"t\(id)","name":"Label","content":"\(text)"}]}
        """
    }

    private func document(axes: String, variants: [String], props: Bool = true, siblings: String = "") -> String {
        let metadata = props ? #","metadata":{"type":"woodcase","woodcase":{"props":{"label":"Label"}}}"# : ""
        return """
        {"version":"2.26","children":[{"type":"page","id":"page","name":"Page 1","children":[
         {"type":"variants","id":"setTag","name":"Tag","reusable":\(axes)\(metadata),"children":[
        \(variants.joined(separator: ",\n"))]}\(siblings)]}]}
        """
    }

    @Test("A request no variant meets draws the first variant, in a default case")
    func defaultCase() throws {
        let json = document(axes: #"{"size":["s","m","l"]}"#, variants: [
            variant("vS", #"{"size":"s"}"#, text: "S"),
            variant("vL", #"{"size":"l"}"#, text: "L"),
        ])
        let tag = try #require(try emitted(json).files["Tag"])
        #expect(tag.contains("        switch size {\n        case .s:\n            sFace\n        case .l:\n            lFace\n        default:\n            sFace\n        }\n"))
    }

    @Test("A variant that asks nothing draws every request, so the body has no switch")
    func oneVariantNoSwitch() throws {
        let json = document(axes: #"{"size":["s","m"]}"#, variants: [
            variant("vAny", "{}", text: "Any"),
        ])
        let tag = try #require(try emitted(json).files["Tag"])
        #expect(tag.contains("    public var body: some View {\n        anyFace\n    }\n"))
        #expect(!tag.contains("switch"))
    }

    @Test("A catch-all variant after the specific ones is the default case")
    func catchAll() throws {
        let json = document(axes: #"{"size":["s","m"]}"#, variants: [
            variant("vS", #"{"size":"s"}"#, text: "S"),
            variant("vAny", "{}", text: "Any"),
        ])
        let tag = try #require(try emitted(json).files["Tag"])
        #expect(tag.contains("        case .s:\n            sFace\n        default:\n            anyFace\n        }\n"))
    }

    @Test("A prop the variants default differently is an optional each variant falls back from")
    func perVariantDefaults() throws {
        let json = document(axes: #"{"tone":["info","warn"]}"#, variants: [
            variant("vInfo", #"{"tone":"info"}"#, text: "Info"),
            variant("vWarn", #"{"tone":"warn"}"#, text: "Warn"),
        ])
        let tag = try #require(try emitted(json).files["Tag"])
        #expect(tag.contains("    public let label: String?\n"))
        #expect(tag.contains("public init(label: String? = nil, tone: Tone = .info) {"))
        #expect(tag.contains("Text(label ?? \"Info\")"))
        #expect(tag.contains("Text(label ?? \"Warn\")"))
    }

    @Test("A prop every variant defaults alike is a plain default")
    func sharedDefaults() throws {
        let json = document(axes: #"{"tone":["info","warn"]}"#, variants: [
            variant("vInfo", #"{"tone":"info"}"#, text: "Same"),
            variant("vWarn", #"{"tone":"warn"}"#, text: "Same"),
        ])
        let tag = try #require(try emitted(json).files["Tag"])
        #expect(tag.contains("public init(label: String = \"Same\", tone: Tone = .info) {"))
        #expect(tag.contains("Text(label)"))
    }

    @Test("An instance of a variant whose default differs passes nothing, and an override of it is an argument")
    func perVariantInstance() throws {
        let screen = """
        ,{"type":"frame","id":"screen","name":"Screen","width":200,"height":100,"layout":"vertical","children":[
         {"type":"ref","id":"a","ref":"setTag","variant":{"tone":"warn"}},
         {"type":"ref","id":"b","ref":"setTag","variant":{"tone":"warn"},"descendants":{"tvWarn":{"content":"Careful"}}}]}
        """
        let json = document(axes: #"{"tone":["info","warn"]}"#, variants: [
            variant("vInfo", #"{"tone":"info"}"#, text: "Info"),
            variant("vWarn", #"{"tone":"warn"}"#, text: "Warn"),
        ], siblings: screen)
        let (files, diagnostics) = try emitted(json)
        let page = try #require(files["Screen"])
        #expect(page.contains("Tag(tone: .warn)\n"))
        #expect(page.contains("Tag(label: \"Careful\", tone: .warn)\n"))
        #expect(diagnostics.filter { $0.message.contains("inlined") }.isEmpty)
    }

    @Test("A role's caller-set state is the view's own Variant enum, not a parameter")
    func attributeState() throws {
        let json = """
        {"version":"2.26","children":[{"type":"page","id":"page","name":"Page 1","children":[
         {"type":"variants","id":"setSel","name":"Chip","reusable":{"size":["s","l"],"state":["default","open"]},
          "metadata":{"type":"woodcase","woodcase":{"role":"select"}},"children":[
          {"type":"frame","id":"vSD","name":"vSD","reusable":{"size":"s","state":"default"},"width":50,"height":20,"fill":"#111111"},
          {"type":"frame","id":"vSS","name":"vSS","reusable":{"size":"s","state":"open"},"width":50,"height":20,"fill":"#222222"},
          {"type":"frame","id":"vLD","name":"vLD","reusable":{"size":"l","state":"default"},"width":80,"height":30,"fill":"#111111"}]}]}]}
        """
        let chip = try #require(try emitted(json).files["Chip"])
        #expect(chip.contains("public enum Variant: String, CaseIterable, Sendable {\n        case open\n    }"))
        #expect(chip.contains("public let variant: Variant?"))
        #expect(chip.contains("if view.variant == .open {"))
        #expect(chip.contains("#Preview(\"s, open\") {\n    Chip(variant: .open)"))
        #expect(!chip.contains("enum State"))
    }
}
