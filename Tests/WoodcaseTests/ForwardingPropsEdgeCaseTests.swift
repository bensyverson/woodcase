//
//  ForwardingPropsEdgeCaseTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Edge cases of props that forward into a nested instance, and of overrides keyed into one:
/// a nested call the body refuses, a default read off the node as the nested instance draws
/// it, a node the nested instance takes out of layout, and components that nest themselves.
struct ForwardingPropsEdgeCaseTests {
    private typealias Documents = ForwardingPropsEdgeCaseDocuments

    /// Buy's own `fontSize` is no prop of ActionButton, so Card's body draws Buy as a copy.
    @Test("SwiftUI leaves out a forward into an instance the body inlines, and inlines an instance overriding it")
    func swiftUIForwardIntoInlinedInstance() throws {
        let files = try Documents.swiftUI(Documents.card(
            buy: #"{"Lbl01": {"content": "Add", "fontSize": 30}}"#, instance: #"{"Buy01/Lbl01": {"content": "Buy"}}"#
        ))
        let card = try Documents.content(files, "Components/Card.swift")
        let screen = try Documents.content(files, "Pages/Screen.swift")
        #expect(!card.contains("buttonLabel"), "\(card)")
        #expect(!screen.contains("Card(buttonLabel:"), "\(screen)")
        #expect(screen.contains("woodcase: inlined from Card"), "\(screen)")
    }

    /// Buy's own override of Note, which ActionButton names no prop for, makes React draw Buy
    /// as a copy.
    @Test("React leaves out a forward into an instance the body inlines, and inlines an instance overriding it")
    func reactForwardIntoInlinedInstance() throws {
        let files = try Documents.react(Documents.card(
            buy: #"{"Nte01": {"content": "soon"}}"#, instance: #"{"Buy01/Lbl01": {"content": "Buy"}}"#
        ))
        let card = try Documents.content(files, "components/Card.tsx")
        let page = files.filter { $0.path.contains("Screen") }.map(\.content).joined()
        #expect(!card.contains("buttonLabel"), "\(card)")
        #expect(!page.contains("buttonLabel="), "\(page)")
    }

    @Test("A forward still passes on where the body calls the nested instance")
    func forwardKeptWhereCalled() throws {
        let files = try Documents.swiftUI(Documents.card(
            buy: #"{"Lbl01": {"content": "Add"}}"#, instance: #"{"Buy01/Lbl01": {"content": "Buy"}}"#
        ))
        #expect(try Documents.content(files, "Components/Card.swift").contains("ActionButton(label: buttonLabel)"))
        #expect(try Documents.content(files, "Pages/Screen.swift").contains("Card(buttonLabel: \"Buy\")"))
    }

    /// ActionButton's Thumb paints nothing; Card's Buy paints it red, which Card() draws.
    @Test("A forward defaults to the nested instance's paint where the inner node paints nothing")
    func paintOverPaintlessNode() throws {
        let files = try Documents.swiftUI(Documents.thumb(fill: nil, buy: ##"{"fill": "#FF0000"}"##))
        let card = try Documents.content(files, "Components/Card.swift")
        #expect(card.contains("tint: Color = Color(hex: 0xFF0000)"), "\(card)")
    }

    /// ActionButton's Thumb paints green; Card's Buy lays a photo over it (which types
    /// ActionButton's `thumb` an image), and Card() draws the photo.
    @Test("A forward defaults to the nested instance's image where the inner node paints a color")
    func imageOverColorNode() throws {
        let files = try Documents.swiftUI(Documents.thumb(
            fill: "#00FF00", buy: #"{"fill": {"type": "image", "url": "photo.png", "mode": "fill"}}"#
        ))
        let card = try Documents.content(files, "Components/Card.swift")
        #expect(card.contains("self.tint = tint ?? "), "\(card)")
    }

    /// Buy's own override takes Label out of the flow, so the outer instance's `x` moves it.
    @Test("An x on a nested node the nested instance positions absolutely changes the drawing")
    func xOnNodeMadeAbsolute() throws {
        let json = Documents.card(buy: #"{"Lbl01": {"layoutPosition": "absolute"}}"#, instance: #"{"Buy01/Lbl01": {"x": 50}}"#)
        let document = try PenParser.parse(Data(json.utf8))
        let card = try #require(ComponentAnalyzer.analyze(document).first { $0.id == "Crd01" })
        let screen = try #require(document.pages[0].children.first { $0.id == "Scr01" })
        guard case let .ref(data)? = screen.kind.inlineChildrenIfPresent?.first?.kind else {
            Issue.record("Screen holds no instance")
            return
        }
        let overrides = InstanceOverrides(of: data, metadata: nil, against: card, nested: NestedComponents(document: document))
        #expect(overrides.unmapped == ["Buy01/Lbl01"])
    }

    /// LoopA holds itself and LoopB, which holds LoopA, with props forwarding round the loop.
    @Test("Codegen and the lint finish on components that nest themselves through forwarding props")
    @MainActor
    func nestingLoops() throws {
        let json = """
        {"version": "2.26", "children": [
          {"id": "LoopA", "type": "frame", "name": "LoopA", "reusable": true, "x": 0, "y": 0, "width": 100, "height": 100,
           "layout": "vertical",
           "metadata": {"type": "woodcase", "woodcase": {"props": {
             "label": "Label", "deep": "ToB/Label", "self": "Me/Label", "far": "ToB/ToA/ToB/Label", "ghost": "Nope"}}},
           "children": [
             {"id": "TxtA1", "type": "text", "name": "Label", "content": "A", "fontFamily": "Inter", "fontSize": 16},
             {"id": "MeA01", "type": "ref", "name": "Me", "ref": "LoopA"},
             {"id": "ToB01", "type": "ref", "name": "ToB", "ref": "LoopB"}
           ]},
          {"id": "LoopB", "type": "frame", "name": "LoopB", "reusable": true, "x": 0, "y": 200, "width": 100, "height": 100,
           "layout": "vertical",
           "metadata": {"type": "woodcase", "woodcase": {"props": {"label": "Label", "back": "ToA/Label"}}},
           "children": [
             {"id": "TxtB1", "type": "text", "name": "Label", "content": "B", "fontFamily": "Inter", "fontSize": 16},
             {"id": "ToA01", "type": "ref", "name": "ToA", "ref": "LoopA"}
           ]},
          {"id": "Scr01", "type": "frame", "name": "Screen", "x": 800, "y": 0, "width": 400, "height": 900, "layout": "vertical",
           "children": [
             {"id": "Inst1", "type": "ref", "name": "A", "ref": "LoopA", "descendants": {"ToB01/TxtB1": {"content": "x"}}}
           ]}
        ]}
        """
        #expect(try !Documents.swiftUI(json).isEmpty)
        #expect(try !Documents.react(json).isEmpty)
        let found = try Documents.findings(json).filter { $0.check.rawValue == "codegen-prop-path" }
        #expect(found.contains { $0.message.contains("`ghost`") })
    }
}
