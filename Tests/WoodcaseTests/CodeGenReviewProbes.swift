//
//  CodeGenReviewProbes.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Review probes for page-spanning codegen and React's drawn variants.
struct CodeGenReviewProbes {
    private func react(_ json: String) throws -> (files: [GeneratedFile], diagnostics: [PenDiagnostic]) {
        let document = try PenParser.parse(Data(json.utf8))
        let collector = PenDiagnosticCollector()
        let files = ReactEmitter.emit(
            document: document, components: ComponentAnalyzer.analyze(document),
            pages: PageAnalyzer.analyze(document), theme: ThemeAnalyzer.analyze(document), diagnostics: collector
        ).files
        return (files, collector.diagnostics)
    }

    private let bar = ##"""
    {"type": "frame", "id": "B", "name": "Bar", "reusable": true, "width": 300, "height": 50, "metadata": {"_role": "tabBar"},
     "children": [{"type": "text", "id": "BL", "name": "Label", "content": "Home", "fontSize": 12}]}
    """##
    private let barHome = ##"""
    {"type": "frame", "id": "BH", "name": "Bar:home", "reusable": true, "width": 300, "height": 50, "fill": "#FF0000",
     "children": [{"type": "text", "id": "HL", "name": "Label", "content": "Home", "fontSize": 12}]}
    """##

    @Test("A state-variant ref told to fill its parent is drawn filling it, not at the component's own width")
    func stateVariantFill() throws {
        let frame = ##"{"type": "frame", "id": "root", "name": "Board", "width": 600, "height": 300, "children": [{"type": "ref", "id": "r", "ref": "BH", "width": "fill_container"}]}"##
        let json = ##"{"version": "2.17", "children": [\##([bar, barHome, frame].joined(separator: ", "))]}"##
        let output = try react(json)
        let page = try #require(output.files.first { $0.path == "pages/Board.tsx" }).content
        #expect(!page.contains("<Bar selected=\"home\" />"), "the fill override is dropped")
        #expect(page.contains(#"width: "100%""#))
    }

    @Test("A ref named with a comment terminator writes no comment of its name: the set is a call")
    func hostileNameInComment() throws {
        let json = ##"""
        {"version":"2.26","children":[{"type":"page","id":"page","name":"Page 1","children":[
         {"type":"variants","id":"setCTA","name":"CTA","reusable":{"size":["small"]},"children":[
          {"type":"frame","id":"vSmal","name":"Small","reusable":{"size":"small"},"width":40,"height":20,"children":[
           {"type":"text","id":"tSmal","content":"Small label"}]}]},
         {"type":"frame","id":"screen","name":"Screen","width":300,"height":300,"children":[
          {"type":"ref","id":"inst1","name":"x */}<script>alert(1)</script>{/*","ref":"setCTA"}]}]}]}
        """##
        let output = try react(json)
        let page = try #require(output.files.first { $0.path == "pages/Screen.tsx" }).content
        #expect(!page.contains("*/}<script>"))
        #expect(!page.contains("<script>"))
        #expect(page.contains("<CTA"))
    }

    @Test("SwiftUI: a name with a newline cannot break out of the inlined-from comment")
    func hostileNameInSwiftComment() throws {
        let json = ##"""
        {"version":"2.26","children":[{"type":"page","id":"page","name":"Page 1","children":[
         {"type":"variants","id":"setCTA","name":"CTA","reusable":{"size":["small"]},"children":[
          {"type":"frame","id":"vSmal","name":"Small","reusable":{"size":"small"},"width":40,"height":20,"children":[
           {"type":"text","id":"tSmal","content":"Small label"}]}]},
         {"type":"frame","id":"screen","name":"Screen","width":300,"height":300,"children":[
          {"type":"ref","id":"inst1","name":"a\nbroken()","ref":"setCTA"}]}]}]}
        """##
        let document = try PenParser.parse(Data(json.utf8))
        let files = try SwiftUIEmitter.emit(
            document: document, components: ComponentAnalyzer.analyze(document),
            pages: PageAnalyzer.analyze(document), theme: ThemeAnalyzer.analyze(document)
        ).files
        let screen = try #require(files.first { $0.path.hasSuffix("Screen.swift") }).content
        #expect(!screen.contains("\nbroken()"))
    }

    private static let collidingPages = ##"""
    {"version":"2.26","children":[
     {"type":"page","id":"p1","name":"One","children":[
      {"type":"frame","id":"c1","name":"card","reusable":true,"width":50,"height":20,"children":[{"type":"text","id":"c1t","content":"lower"}]},
      {"type":"frame","id":"h1","name":"home","width":100,"height":100,"children":[{"type":"ref","id":"h1r","ref":"c2"}]},
      {"type":"frame","id":"k1","name":"Card","width":100,"height":100}]},
     {"type":"page","id":"p2","name":"Two","children":[
      {"type":"frame","id":"c2","name":"Card","reusable":true,"width":50,"height":20,"children":[{"type":"text","id":"c2t","content":"upper"}]},
      {"type":"frame","id":"h2","name":"Home","width":100,"height":100,"children":[{"type":"ref","id":"h2r","ref":"c1"}]},
      {"type":"frame","id":"h3","name":"HOME","width":100,"height":100}]}]}
    """##

    @Test("Names shared across pages, case aside, give every file one case-insensitive path, in both targets")
    func collidingNamesAcrossPages() throws {
        let document = try PenParser.parse(Data(Self.collidingPages.utf8))
        let reactFiles = ReactEmitter.emit(
            document: document, components: ComponentAnalyzer.analyze(document),
            pages: PageAnalyzer.analyze(document), theme: ThemeAnalyzer.analyze(document)
        ).files
        let swiftFiles = try SwiftUIEmitter.emit(
            document: document, components: ComponentAnalyzer.analyze(document),
            pages: PageAnalyzer.analyze(document), theme: ThemeAnalyzer.analyze(document)
        ).files
        for files in [reactFiles, swiftFiles] {
            let paths = files.map { $0.path.lowercased() }
            #expect(Set(paths).count == paths.count, "\(paths)")
        }
        let have = Set(reactFiles.map(\.path))
        for file in reactFiles where file.path.hasPrefix("pages/") || file.path.hasPrefix("components/") {
            for tag in file.content.matches(of: /<([A-Z]\w*)/).map({ String($0.output.1) }) {
                #expect(have.contains("components/\(tag).tsx"), "\(file.path) renders <\(tag)>")
            }
        }
        let home = try #require(reactFiles.first { $0.path == "pages/Home.tsx" }).content
        #expect(home.contains("lower") || home.contains("Card"), "page one's home draws card from page two")
    }
}
