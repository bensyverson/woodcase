//
//  ReactVariantSetInstanceTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// An instance of a variants set is a call to the set's component, with a prop per
/// parameter axis that differs from the default, unless something no call carries forces a
/// copy (`codegen-variant-sets.pen`'s `Screen`).
struct ReactVariantSetInstanceTests {
    private func screen() throws -> (content: String, run: ReactVariantSetEmitTests.Run) {
        let run = try ReactVariantSetEmitTests.run()
        return try (run.content("pages/Screen.tsx"), run)
    }

    /// The calls of `name` in `content`, each on one line without its `style`: a root of a
    /// fixed size takes `flexShrink: 0` there, which every call of it writes.
    private func calls(_ name: String, in content: String) -> [String] {
        content.matches(of: /<([A-Z]\w*)\b[^>]*\/>/).filter { $0.output.1 == name }.map { match in
            String(content[match.range])
                .replacing(/\s+/, with: " ")
                .replacing(/style=\{\{.*?\}\}\s*/, with: "")
        }
    }

    /// The warnings the emit gave for `nodeID`.
    private func warnings(_ run: ReactVariantSetEmitTests.Run, for nodeID: String) -> [PenDiagnostic] {
        run.diagnostics.diagnostics.filter { $0.nodeID == nodeID && $0.severity == .warning }
    }

    @Test("An instance asking the defaults is a call with no props")
    func defaults() throws {
        let (content, run) = try screen()
        #expect(calls("Button", in: content).contains("<Button />"))
        #expect(calls("InfoCard", in: content).contains("<InfoCard />"))
        #expect(warnings(run, for: "instDefault").isEmpty)
        #expect(warnings(run, for: "instCompact").isEmpty)
    }

    @Test("An instance asking another size writes only that prop")
    func argument() throws {
        let (content, run) = try screen()
        #expect(calls("Button", in: content).contains("<Button size=\"large\" />"))
        #expect(warnings(run, for: "instLarge").isEmpty)
        let badges = calls("Badge", in: content)
        #expect(badges.contains("<Badge size=\"m\" tone=\"warn\" />"), "two axes, in the order of their names")
        #expect(badges.contains("<Badge size=\"m\" />"), "the first tone is the default")
    }

    @Test("An override a prop carries is that prop, in the variant the instance draws")
    func carriedOverride() throws {
        let (content, run) = try screen()
        #expect(calls("Button", in: content).contains("<Button label=\"Go\" />"))
        #expect(calls("InfoCard", in: content).contains("<InfoCard density=\"detailed\" subtitle=\"Down 3%\" title=\"Churn\" />"))
        #expect(warnings(run, for: "instLabel").isEmpty)
        #expect(warnings(run, for: "instDetailed").isEmpty)
    }

    @Test("An override no prop carries inlines the variant, with a warning")
    func unmappedOverride() throws {
        let (content, run) = try screen()
        let copy = warnings(run, for: "instUnmapped")
        #expect(copy.count == 1)
        #expect(copy.first?.message.contains("lblRegDef") == true)
        #expect(content.contains("#FF0000") || content.contains("#ff0000"), "the override is drawn")
        #expect(content.contains("Customized from: Button"))
    }

    @Test("A pointer state React cannot pin inlines the variant, with a warning")
    func pinnedPointerState() throws {
        let (_, run) = try screen()
        for id in ["instHover", "instVariantNode"] {
            let copy = warnings(run, for: id)
            #expect(copy.count == 1, "\(id) inlines with one warning")
            #expect(copy.first?.message.contains("hover") == true)
        }
    }

    @Test("A state the designer did not draw for those values inlines, with a warning")
    func undrawnState() throws {
        let (_, run) = try screen()
        let copy = warnings(run, for: "instUndrawn")
        #expect(copy.count == 1)
        #expect(copy.first?.message.contains("pressed") == true)
        #expect(copy.first?.message.contains("leaves variants sets out") == false, "the set is a component now")
    }

    @Test("The page imports each set it calls, once")
    func imports() throws {
        let (content, _) = try screen()
        for name in ["Button", "InfoCard", "Badge"] {
            #expect(content.components(separatedBy: "import { \(name) } from \"../components/\(name)\";").count == 2)
        }
    }

    @Test("No tag the page writes lacks a file")
    func everyTagHasAFile() throws {
        let run = try ReactVariantSetEmitTests.run()
        let paths = Set(run.files.map(\.path))
        var tags: Set<String> = []
        defer { #expect(tags.isSuperset(of: ["Button", "InfoCard", "Badge"]), "the page calls the sets") }
        for file in run.files where file.path.hasPrefix("components/") || file.path.hasPrefix("pages/") {
            let declared = Set(file.content.matches(of: /function ([A-Z]\w*)\(/).map { String($0.output.1) })
            for tag in file.content.matches(of: /<([A-Z]\w*)/).map({ String($0.output.1) }) where !declared.contains(tag) {
                tags.insert(tag)
                #expect(paths.contains("components/\(tag).tsx"), "\(file.path) renders <\(tag)> with no file")
            }
        }
    }

    // MARK: - Pinning a state React can pin

    private static let structural = Data(#"""
    {"version":"2.26","children":[{"type":"page","id":"page","name":"Page 1","children":[
     {"type":"variants","id":"setMenu","name":"Menu","reusable":{"size":["s","m"],"state":["rest","open"]},
      "metadata":{"type":"woodcase","woodcase":{"role":"select"}},"children":[
      {"type":"frame","id":"menuS","name":"menuS","reusable":{"size":"s","state":"rest"},"width":40,"height":20,"children":[
       {"type":"text","id":"tS","name":"Label","content":"Pick"}]},
      {"type":"frame","id":"menuSOpen","name":"menuSOpen","reusable":{"size":"s","state":"open"},"width":40,"height":40,"children":[
       {"type":"text","id":"tSO","name":"Label","content":"Pick"},{"type":"text","id":"tSO2","name":"Extra","content":"One"}]},
      {"type":"frame","id":"menuM","name":"menuM","reusable":{"size":"m","state":"rest"},"width":80,"height":20,"children":[
       {"type":"text","id":"tM","name":"Label","content":"Pick"}]}]},
     {"type":"frame","id":"screen","name":"Screen","width":300,"height":300,"children":[
      {"type":"ref","id":"pinned","name":"pinned","ref":"setMenu","variant":{"state":"open"}}]}]}]}
    """#.utf8)

    @Test("A structural state is pinned by its boolean prop")
    func pinnedStructural() throws {
        let document = try PenParser.parse(Self.structural)
        let diagnostics = PenDiagnosticCollector()
        let files = ReactEmitter.emit(
            document: document, components: ComponentAnalyzer.analyze(document),
            pages: PageAnalyzer.analyze(document), theme: ThemeAnalyzer.analyze(document), diagnostics: diagnostics
        ).files
        let menu = try #require(files.first { $0.path == "components/Menu.tsx" }).content
        let screen = try #require(files.first { $0.path == "pages/Screen.tsx" }).content
        #expect(menu.contains("  open?: boolean;"), "the structural state is a prop")
        #expect(calls("Menu", in: screen) == ["<Menu open />"], "\(screen)")
        #expect(!diagnostics.diagnostics.contains { $0.nodeID == "pinned" })
    }

    // MARK: - A set the module has no component for

    private static let hostile = Data(#"""
    {"version":"2.26","children":[{"type":"page","id":"page","name":"Page 1","children":[
     {"type":"variants","id":"setCTA","name":"CTA","reusable":{"size":["small"]},"children":[
      {"type":"frame","id":"vSmal","name":"Small","reusable":{"size":"small"},"width":40,"height":20,"children":[
       {"type":"text","id":"tSmal","content":"Small label"}]}]},
     {"type":"variants","id":"setNone","name":"None","reusable":{"size":["small"]},"children":[]},
     {"type":"frame","id":"screen","name":"Screen","width":300,"height":300,"children":[
      {"type":"ref","id":"inst1","name":"x */}<script>alert(1)</script>{/*","ref":"setCTA"},
      {"type":"ref","id":"inst2","name":"y","ref":"setNone"}]}]}]}
    """#.utf8)

    @Test("Given no component for a set, its instance is the variant inlined under a comment that its name cannot end")
    func undeclaredSet() throws {
        let document = try PenParser.parse(Self.hostile)
        let diagnostics = PenDiagnosticCollector()
        let files = ReactEmitter.emit(
            document: document, components: ComponentAnalyzer.analyze(document).filter { !$0.isVariantSet },
            pages: PageAnalyzer.analyze(document), theme: ThemeAnalyzer.analyze(document), diagnostics: diagnostics
        ).files
        let screen = try #require(files.first { $0.path == "pages/Screen.tsx" }).content
        #expect(!screen.contains("*/}<script>"))
        #expect(screen.contains("Inlined from variants set: x * /}"))
        #expect(diagnostics.diagnostics.contains { $0.nodeID == "inst1" && $0.message.contains("no component") })
    }

    @Test("A set that draws nothing is a component that renders nothing, and its instance a bare call")
    func emptySet() throws {
        let document = try PenParser.parse(Self.hostile)
        let files = ReactEmitter.emit(
            document: document, components: ComponentAnalyzer.analyze(document),
            pages: PageAnalyzer.analyze(document), theme: ThemeAnalyzer.analyze(document)
        ).files
        let none = try #require(files.first { $0.path == "components/None.tsx" }).content
        let screen = try #require(files.first { $0.path == "pages/Screen.tsx" }).content
        #expect(none.contains("export function None("))
        #expect(none.contains("return null;"))
        #expect(calls("None", in: screen) == ["<None />"])
        #expect(!screen.contains("<script>"))
    }
}
