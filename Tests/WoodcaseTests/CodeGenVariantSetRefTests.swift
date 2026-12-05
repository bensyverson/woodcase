//
//  CodeGenVariantSetRefTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// React leaves variants sets out, so an instance of one is drawn as the variant
/// it asks for, inlined, rather than called as a component the output does not hold.
struct CodeGenVariantSetRefTests {
    private static let file = Data(#"""
    {"version":"2.26","children":[{"type":"page","id":"page","name":"Page 1","children":[
     {"type":"variants","id":"setCTA","name":"CTA","reusable":{"size":["small","large"]},"children":[
      {"type":"frame","id":"vSmal","name":"Small","reusable":{"size":"small"},"width":40,"height":20,"children":[
       {"type":"text","id":"tSmal","content":"Small label"}]},
      {"type":"frame","id":"vLarg","name":"Large","reusable":{"size":"large"},"width":120,"height":40,"children":[
       {"type":"text","id":"tLarg","content":"Large label"}]}]},
     {"type":"frame","id":"screen","name":"Screen","width":300,"height":300,"children":[
      {"type":"ref","id":"inst1","name":"CTA","ref":"setCTA","variant":{"size":"large"}}]},
     {"type":"frame","id":"card","name":"Card","reusable":true,"width":200,"height":100,"children":[
      {"type":"ref","id":"inner","name":"Inner","ref":"setCTA"}]}]}]}
    """#.utf8)

    private func parsed() throws -> PenDocument {
        try PenParser.parse(Self.file)
    }

    @Test("React draws an instance of a variants set as the variant it asks for, with no call to a missing component")
    func react() throws {
        let document = try parsed()
        let diagnostics = PenDiagnosticCollector()
        let files = ReactEmitter.emit(
            document: document,
            components: ComponentAnalyzer.analyze(document),
            pages: PageAnalyzer.analyze(document),
            theme: ThemeAnalyzer.analyze(document),
            diagnostics: diagnostics
        ).files
        let screen = try #require(files.first { $0.path == "pages/Screen.tsx" }).content
        let card = try #require(files.first { $0.path == "components/Card.tsx" }).content
        #expect(screen.contains("Large label"))
        #expect(!screen.contains("Small label"))
        #expect(card.contains("Small label"), "the default variant is the first")
        let paths = Set(files.map(\.path))
        for file in files where file.path.hasPrefix("components/") || file.path.hasPrefix("pages/") {
            for tag in file.content.matches(of: /<([A-Z]\w*)/).map({ String($0.output.1) }) {
                #expect(paths.contains("components/\(tag).tsx"), "\(file.path) renders <\(tag)> with no file")
            }
        }
        #expect(diagnostics.diagnostics.contains { $0.stage == .codeGen && $0.message.contains("CTA") })
    }

    @Test("A variant that places its own set ends the inlining")
    func selfPlacing() throws {
        let looping = Data(#"""
        {"version":"2.26","children":[{"type":"page","id":"page","name":"Page 1","children":[
         {"type":"variants","id":"setCTA","name":"CTA","reusable":{"size":["small"]},"children":[
          {"type":"frame","id":"vSmal","name":"Small","reusable":{"size":"small"},"width":40,"height":20,"children":[
           {"type":"ref","id":"again","name":"Again","ref":"setCTA"}]}]},
         {"type":"frame","id":"screen","name":"Screen","width":300,"height":300,"children":[
          {"type":"ref","id":"inst1","name":"CTA","ref":"setCTA"}]}]}]}
        """#.utf8)
        let document = try PenParser.parse(looping)
        let files = ReactEmitter.emit(
            document: document,
            components: ComponentAnalyzer.analyze(document),
            pages: PageAnalyzer.analyze(document),
            theme: ThemeAnalyzer.analyze(document)
        ).files
        #expect(files.contains { $0.path == "pages/Screen.tsx" })
    }

    @Test("SwiftUI calls the set's view, which draws every variant")
    func swiftUI() throws {
        let document = try parsed()
        let files = try SwiftUIEmitter.emit(
            document: document,
            components: ComponentAnalyzer.analyze(document),
            pages: PageAnalyzer.analyze(document),
            theme: ThemeAnalyzer.analyze(document)
        ).files
        let screen = try #require(files.first { $0.path.hasSuffix("Screen.swift") }).content
        let card = try #require(files.first { $0.path.hasSuffix("Card.swift") }).content
        let cta = try #require(files.first { $0.path.hasSuffix("Components/CTA.swift") }).content
        #expect(screen.contains("CTA(size: .large)"))
        #expect(card.contains("CTA()"))
        #expect(!screen.contains("Large label"))
        #expect(cta.contains("Large label") && cta.contains("Small label"))
    }

    @Test("SwiftUI ends a set whose variant places the set itself")
    func swiftUISelfPlacing() throws {
        let looping = Data(#"""
        {"version":"2.26","children":[{"type":"page","id":"page","name":"Page 1","children":[
         {"type":"variants","id":"setCTA","name":"CTA","reusable":{"size":["small"]},"children":[
          {"type":"frame","id":"vSmal","name":"Small","reusable":{"size":"small"},"width":40,"height":20,"children":[
           {"type":"ref","id":"again","name":"Again","ref":"setCTA"}]}]},
         {"type":"frame","id":"screen","name":"Screen","width":300,"height":300,"children":[
          {"type":"ref","id":"inst1","name":"CTA","ref":"setCTA"}]}]}]}
        """#.utf8)
        let document = try PenParser.parse(looping)
        let files = try SwiftUIEmitter.emit(
            document: document,
            components: ComponentAnalyzer.analyze(document),
            pages: PageAnalyzer.analyze(document),
            theme: ThemeAnalyzer.analyze(document)
        ).files
        #expect(files.contains { $0.path.hasSuffix("Pages/Screen.swift") })
    }
}
