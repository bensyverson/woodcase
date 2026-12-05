//
//  ForwardingPropsEdgeCaseDocuments.swift
//  WoodcaseTests
//

import Foundation
@testable import Woodcase

/// The small documents the forwarding-prop edge-case suites build, and the emitters they run.
enum ForwardingPropsEdgeCaseDocuments {
    /// ActionButton (a `label` prop on Label, and a Note no prop reads) nested in Card as
    /// `Buy`, whose own overrides are `buy`; Card's `buttonLabel` forwards to `label`. A page
    /// holds one Card instance whose overrides are `instance`, keyed by `Buy01/<innerID>`.
    static func card(buy: String, instance: String) -> String {
        """
        {"version": "2.26", "children": [
          {"id": "Btn01", "type": "frame", "name": "ActionButton", "reusable": true, "x": 0, "y": 0, "width": 120, "height": 40,
           "layout": "vertical", "fill": "#2563EB",
           "metadata": {"type": "woodcase", "woodcase": {"props": {"label": "Label"}}},
           "children": [
             {"id": "Lbl01", "type": "text", "name": "Label", "content": "Go", "fill": "#FFFFFF", "fontFamily": "Inter", "fontSize": 16},
             {"id": "Nte01", "type": "text", "name": "Note", "content": "n/a", "fill": "#FFFFFF", "fontFamily": "Inter", "fontSize": 16}
           ]},
          {"id": "Crd01", "type": "frame", "name": "Card", "reusable": true, "x": 0, "y": 100, "width": 240, "height": 120,
           "layout": "vertical", "fill": "#FFFFFF",
           "metadata": {"type": "woodcase", "woodcase": {"props": {"buttonLabel": "Buy/Label"}}},
           "children": [
             {"id": "Buy01", "type": "ref", "name": "Buy", "ref": "Btn01", "descendants": \(buy)}
           ]},
          {"id": "Scr01", "type": "frame", "name": "Screen", "x": 800, "y": 0, "width": 400, "height": 900, "layout": "vertical",
           "fill": "#FFFFFF",
           "children": [
             {"id": "Inst1", "type": "ref", "name": "Custom", "ref": "Crd01", "descendants": \(instance)}
           ]}
        ]}
        """
    }

    /// ActionButton's `Thumb` frame (fill `thumbFill`, or none) under a `thumb` prop, nested
    /// in Card as `Buy` with Buy's own override of it `buy`; Card's `tint` forwards to `thumb`.
    static func thumb(fill thumbFill: String?, buy: String) -> String {
        let fill = thumbFill.map { ", \"fill\": \"\($0)\"" } ?? ""
        return """
        {"version": "2.26", "children": [
          {"id": "Btn01", "type": "frame", "name": "ActionButton", "reusable": true, "x": 0, "y": 0, "width": 120, "height": 40,
           "layout": "vertical",
           "metadata": {"type": "woodcase", "woodcase": {"props": {"thumb": "Thumb"}}},
           "children": [
             {"id": "Th001", "type": "frame", "name": "Thumb", "width": 20, "height": 20\(fill)}
           ]},
          {"id": "Crd01", "type": "frame", "name": "Card", "reusable": true, "x": 0, "y": 100, "width": 240, "height": 120,
           "layout": "vertical",
           "metadata": {"type": "woodcase", "woodcase": {"props": {"tint": "Buy/Thumb"}}},
           "children": [
             {"id": "Buy01", "type": "ref", "name": "Buy", "ref": "Btn01", "descendants": {"Th001": \(buy)}}
           ]}
        ]}
        """
    }

    /// The files `generate swiftui` writes for `json`.
    static func swiftUI(_ json: String) throws -> [GeneratedFile] {
        let document = try PenParser.parse(Data(json.utf8))
        return try SwiftUIEmitter.emit(
            document: document, components: ComponentAnalyzer.analyze(document),
            pages: PageAnalyzer.analyze(document), theme: ThemeAnalyzer.analyze(document)
        ).files
    }

    /// The files `generate react` writes for `json`.
    static func react(_ json: String) throws -> [GeneratedFile] {
        let document = try PenParser.parse(Data(json.utf8))
        return ReactEmitter.emit(
            document: document, components: ComponentAnalyzer.analyze(document),
            pages: PageAnalyzer.analyze(document), theme: ThemeAnalyzer.analyze(document)
        ).files
    }

    /// The content of the one file of `files` whose path ends in `suffix`.
    static func content(_ files: [GeneratedFile], _ suffix: String) throws -> String {
        guard let file = files.first(where: { $0.path.hasSuffix(suffix) }) else { throw Missing.file(suffix) }
        return file.content
    }

    /// The lint's findings for `json`.
    @MainActor
    static func findings(_ json: String) throws -> [LintFinding] {
        try DocumentLinter.findings(in: EditableDocument(from: PenParser.parse(Data(json.utf8))))
    }

    /// A file the emitter did not write.
    enum Missing: Error {
        case file(String)
    }
}
