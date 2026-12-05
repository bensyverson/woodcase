//
//  InstanceRootDrawingKeyCodegenTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// A `ref`'s own `metadata.woodcase` keys that change what its root draws (a dash, a miter
/// limit, a blend mode) reach generated code, where parsing keeps the file's native
/// `strokeDash`.
struct InstanceRootDrawingKeyCodegenTests {
    private static let component = ##"""
    {"type":"frame","id":"Cmp01","name":"Card","reusable":true,"width":100,"height":100,"stroke":"#000000","strokeWidth":2,
     "children":[{"type":"rectangle","id":"Rec01","name":"Box","width":50,"height":50}]}
    """##

    private static let dashedComponent = ##"""
    {"type":"frame","id":"Cmp01","name":"Card","reusable":true,"width":100,"height":100,"stroke":"#000000","strokeWidth":2,
     "strokeDash":[8,4],"children":[{"type":"rectangle","id":"Rec01","name":"Box","width":50,"height":50}]}
    """##

    private static let descendantOverride = #","descendants":{"Rec01":{"opacity":0.5}}"#

    private static func document(_ reference: String, component: String) throws -> PenDocument {
        let screen = #"{"type":"frame","id":"Scr01","name":"Screen","width":300,"height":300,"children":[{"type":"ref","id":"Ref01","name":"Inst","ref":"Cmp01"\#(reference)}]}"#
        return try PenParser.parse(Data(
            #"{"version":"2.26","children":[{"type":"page","id":"page","name":"Page 1","children":[\#(component),\#(screen)]}]}"#.utf8
        ))
    }

    private static func swiftScreen(_ reference: String, component: String = component) throws -> String {
        let document = try document(reference, component: component)
        let result = try SwiftUIEmitter.emit(
            document: document, components: ComponentAnalyzer.analyze(document),
            pages: PageAnalyzer.analyze(document), theme: ThemeAnalyzer.analyze(document)
        )
        return try screen(result)
    }

    private static func reactScreen(_ reference: String, component: String = component) throws -> String {
        let document = try document(reference, component: component)
        let result = ReactEmitter.emit(
            document: document, components: ComponentAnalyzer.analyze(document),
            pages: PageAnalyzer.analyze(document), theme: ThemeAnalyzer.analyze(document)
        )
        return try screen(result)
    }

    private static func screen(_ result: EmitResult) throws -> String {
        try #require(result.files.first { $0.path.contains("Screen.") }).content
    }

    private static func woodcase(_ keys: String) -> String {
        #","metadata":{"type":"woodcase","woodcase":{\#(keys)}}"#
    }

    // MARK: - The dash

    /// Whether React draws a dash: a dasharray, or a box's dashes fitted to each side and
    /// stroked as many subpaths (leaf jCIsgI).
    private static func drawsDashes(_ screen: String) -> Bool {
        screen.lowercased().contains("dasharray") || screen.components(separatedBy: "\n").contains { line in
            line.contains("stroke=") && line.filter { $0 == "M" }.count > 4
        }
    }

    @Test("SwiftUI draws the dash Pen writes on an instance's root")
    func swiftRootDash() throws {
        // A box's dash is fitted to each side (leaf jCIsgI): a shape of its dashes, stroked.
        let screen = try Self.swiftScreen(#","strokeDash":[6,3]"#)
        #expect(screen.contains("dash: [6, 3]") || screen.contains("fitted to each side"), "\(screen)")
    }

    @Test("React's inlined instance draws the dash Pen writes on its root")
    func reactInlinedRootDash() throws {
        let screen = try Self.reactScreen(#","strokeDash":[6,3]"# + Self.descendantOverride)
        #expect(Self.drawsDashes(screen), "\(screen)")
    }

    @Test("React inlines an instance whose only override is its root's dash, and draws it")
    func reactRootDashAlone() throws {
        let screen = try Self.reactScreen(#","strokeDash":[6,3]"#)
        #expect(Self.drawsDashes(screen), "\(screen)")
    }

    @Test("SwiftUI draws an instance that clears its component's dash solid")
    func swiftClearedDash() throws {
        let screen = try Self.swiftScreen(#","strokeDash":[]"#, component: Self.dashedComponent)
        #expect(screen.contains("woodcase: inlined from Card"), "\(screen)")
        #expect(!screen.contains("dash:"), "\(screen)")
    }

    @Test("React draws an instance that clears its component's dash solid")
    func reactClearedDash() throws {
        let screen = try Self.reactScreen(#","strokeDash":[]"#, component: Self.dashedComponent)
        #expect(screen.contains("Customized from: Card"), "\(screen)")
        #expect(!screen.lowercased().contains("dasharray"), "\(screen)")
    }

    // MARK: - The miter limit and the blend mode

    @Test("SwiftUI strokes an instance with its root's miter limit")
    func swiftRootMiterLimit() throws {
        // Under the 1.41 miter of a right angle, so the corners bevel and the limit is written.
        let screen = try Self.swiftScreen(Self.woodcase(#""strokeMiterLimit":1.2"#))
        #expect(screen.contains("miterLimit: 1.2"), "\(screen)")
    }

    @Test("SwiftUI blends an instance by its root's blend mode")
    func swiftRootBlendMode() throws {
        let screen = try Self.swiftScreen(Self.woodcase(#""blendMode":"multiply""#))
        #expect(screen.contains(".blendMode(.multiply)"), "\(screen)")
    }

    @Test("React blends an instance by its root's blend mode")
    func reactRootBlendMode() throws {
        let screen = try Self.reactScreen(Self.woodcase(#""blendMode":"multiply""#))
        #expect(screen.contains("mixBlendMode: \"multiply\""), "\(screen)")
    }

    // MARK: - What changes nothing

    @Test("An instance whose root keys draw nothing new is still a call", arguments: [
        #","strokeDash":[8,4]"#,
        #","metadata":{"type":"woodcase","woodcase":{"blendMode":"normal"}}"#,
        #","metadata":{"type":"woodcase","woodcase":{"locked":true}}"#,
    ])
    func unchangedRootIsACall(reference: String) throws {
        let swift = try Self.swiftScreen(reference, component: Self.dashedComponent)
        #expect(!swift.contains("inlined from"), "\(swift)")
        let react = try Self.reactScreen(reference, component: Self.dashedComponent)
        #expect(react.contains("<Card"), "\(react)")
    }
}
