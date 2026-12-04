//
//  ReactEmitterStateVariantRefTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A `ref` to a tab bar's state variant is a call pinning the state only when the call
/// draws what the instance does; one that overrides what the variant's tree holds is the
/// variant inlined, as SwiftUI judges it.
struct ReactEmitterStateVariantRefTests {
    private let bar = ##"""
    {"type": "frame", "id": "B", "name": "Bar", "reusable": true, "width": 300, "height": 50, "metadata": {"_role": "tabBar"},
     "children": [{"type": "text", "id": "BL", "name": "Label", "content": "Home", "fontSize": 12}]}
    """##

    private let barHome = ##"""
    {"type": "frame", "id": "BH", "name": "Bar:home", "reusable": true, "width": 300, "height": 50, "fill": "#FF0000",
     "children": [{"type": "text", "id": "HL", "name": "Label", "content": "Home", "fontSize": 12}]}
    """##

    private func screen(_ instance: String) throws -> (page: String, diagnostics: [PenDiagnostic]) {
        let frame = ##"{"type": "frame", "id": "root", "name": "Board", "width": 400, "height": 300, "children": [\##(instance)]}"##
        let json = ##"{"version": "2.17", "children": [\##([bar, barHome, frame].joined(separator: ", "))]}"##
        let document = try PenParser.parse(Data(json.utf8))
        let diagnostics = PenDiagnosticCollector()
        let files = ReactEmitter.emit(
            document: document, components: ComponentAnalyzer.analyze(document),
            pages: PageAnalyzer.analyze(document), theme: ThemeAnalyzer.analyze(document), diagnostics: diagnostics
        ).files
        return try (#require(files.first { $0.path == "pages/Board.tsx" }).content, diagnostics.diagnostics)
    }

    @Test("A plain ref to a state variant is a call pinning the state")
    func plain() throws {
        let (page, _) = try screen(##"{"type": "ref", "id": "r", "ref": "BH"}"##)
        #expect(page.contains("<Bar selected=\"home\" />"))
    }

    @Test("A ref to a state variant that overrides its tree is the variant inlined, with its override")
    func overridden() throws {
        let (page, diagnostics) = try screen(
            ##"{"type": "ref", "id": "r", "ref": "BH", "descendants": {"HL": {"content": "Welcome"}}}"##
        )
        #expect(!page.contains("selected="))
        #expect(page.contains("Welcome"))
        #expect(diagnostics.contains { $0.stage == .codeGen && $0.message.contains("HL") })
    }

    @Test("A ref to a state variant that resizes or restyles its root is inlined too")
    func rootOverridden() throws {
        let (page, _) = try screen(##"{"type": "ref", "id": "r", "ref": "BH", "width": 200, "fill": "#00FF00"}"##)
        #expect(!page.contains("selected="))
    }
}
