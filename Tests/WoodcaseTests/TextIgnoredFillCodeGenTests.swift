//
//  TextIgnoredFillCodeGenTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// How React and SwiftUI write a text whose growth ignores a `fill_container` it writes.
///
/// Pen 0.3.22 still counts such a fill on its parent's main axis: it takes a fill's share
/// from its siblings, though the text is drawn at its own size
/// (`layout-text-ignored-fill`: in a 400 row of a fill, an auto fill text and a 50, the
/// fill is 175 wide). So each emitter writes the share as it writes a fill sibling's,
/// with the text at its own size at the start of it — only beside a sibling that fills the
/// main axis, as no other child's rect changes without one (``IgnoredTextFillShares``).
/// Across the parent the fill only leaves the text out of a `fit_content` parent's size,
/// which neither framework's stacks can say, so nothing is written there.
struct TextIgnoredFillCodeGenTests {
    private static let rect = ##"{"type": "rectangle", "id": "R", "name": "Bar", "width": "fill_container", "height": "fill_container", "fill": "#FF0000"}"##

    private static let fixedRect = ##"{"type": "rectangle", "id": "R", "name": "Bar", "width": 50, "height": 50, "fill": "#FF0000"}"##

    /// A document whose `Card` component and `Board` page are each a frame of `layout` —
    /// unwritten when `nil`, Pen's default row, as Pen saves every row — holding `sibling`
    /// (a filling rectangle unless told otherwise) and a text with `properties`.
    private func document(layout: String?, text properties: String, sibling: String = rect) throws -> PenDocument {
        let written = layout.map { #""layout": "\#($0)", "# } ?? ""
        return try PenParser.parse(Data("""
        {"version": "2.26", "children": [
          {"type": "frame", "id": "Card1", "name": "Card", "reusable": true, \(written)"width": 300, "height": 200,
           "children": [\(sibling), {"type": "text", "id": "Lbl01", "name": "Label", "content": "Label", "fill": "#000000", \(properties)}]},
          {"type": "frame", "id": "Board1", "name": "Board", "x": 400, "y": 0, \(written)"width": 300, "height": 200,
           "children": [\(sibling), {"type": "text", "id": "Txt01", "name": "Words", "content": "Words", "fill": "#000000", \(properties)}]}
        ]}
        """.utf8))
    }

    /// The `style` the React emitter writes for the text of ``document(layout:text:sibling:)``.
    private func reactStyle(layout: String?, text properties: String, sibling: String = rect) throws -> String {
        let document = try document(layout: layout, text: properties, sibling: sibling)
        let files = ReactEmitter.emit(
            document: document, components: ComponentAnalyzer.analyze(document), theme: ThemeAnalyzer.analyze(document)
        ).files
        let card = try #require(files.first { $0.path == "components/Card.tsx" }).content
        let start = try #require(card.range(of: "<p"))
        let end = try #require(card[start.upperBound...].range(of: "</p>"))
        return String(card[start.lowerBound ..< end.lowerBound])
    }

    /// The SwiftUI source of the `Board` page of ``document(layout:text:sibling:)``.
    private func swiftUIPage(layout: String?, text properties: String, sibling: String = rect) throws -> String {
        let document = try document(layout: layout, text: properties, sibling: sibling)
        let result = try SwiftUIEmitter.emit(
            document: document, components: [], pages: PageAnalyzer.analyze(document), theme: ThemeAnalyzer.analyze(document)
        )
        return try #require(result.files.first { $0.path.hasSuffix("Pages/Board.swift") }).content
    }

    // MARK: - React

    @Test("React: an auto text's ignored fill width in a row takes a fill's share, as its fill sibling does")
    func reactRowShare() throws {
        let style = try reactStyle(layout: "horizontal", text: ##""width": "fill_container""##)
        #expect(style.contains(##"width: "100%""##), "\(style)")
        #expect(style.contains(##"whiteSpace: "pre""##), "\(style)")
        // Across the row the fill only leaves the text out of a fit parent: nothing is written.
        let across = try reactStyle(layout: "horizontal", text: ##""width": "fill_container", "height": "fill_container""##)
        #expect(across.contains(##"width: "100%""##) && !across.contains("height:"), "\(across)")
        // An ignored number is no share, and still not written.
        #expect(try !reactStyle(layout: "horizontal", text: ##""width": 60"##).contains("width:"))
    }

    @Test("React: in a row whose layout is unwritten, as Pen saves every row, the text takes the share too")
    func reactDefaultRowShare() throws {
        let style = try reactStyle(layout: nil, text: ##""width": "fill_container""##)
        #expect(style.contains(##"width: "100%""##), "\(style)")
    }

    @Test("React: an auto text's ignored fill height in a column takes a fill's share")
    func reactColumnShare() throws {
        let style = try reactStyle(layout: "vertical", text: ##""height": "fill_container", "width": "fill_container""##)
        #expect(style.contains(##"height: "100%""##), "\(style)")
        #expect(!style.contains("width:"), "\(style)")
    }

    @Test("React: a fixed-width text's ignored fill height in a column takes a fill's share")
    func reactFixedWidthColumnShare() throws {
        let style = try reactStyle(
            layout: "vertical", text: ##""width": 90, "height": "fill_container", "textGrowth": "fixed-width""##
        )
        #expect(style.contains(##"height: "100%""##), "\(style)")
        #expect(style.contains("width: 90"), "\(style)")
    }

    @Test("React: with no sibling filling the row, the text takes no share, as no rect would change")
    func reactNoFillSibling() throws {
        let style = try reactStyle(layout: "horizontal", text: ##""width": "fill_container""##, sibling: Self.fixedRect)
        #expect(!style.contains("width:"), "\(style)")
    }

    // MARK: - SwiftUI

    @Test("SwiftUI: an auto text's ignored fill width in a row fills its share, the text leading in it")
    func swiftUIRowShare() throws {
        let page = try swiftUIPage(layout: "horizontal", text: ##""width": "fill_container""##)
        #expect(page.contains(".fixedSize()\n"), "\(page)")
        #expect(page.contains(".frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)"), "\(page)")
    }

    @Test("SwiftUI: an auto text's ignored fill height in a column fills its share, the text at its top")
    func swiftUIColumnShare() throws {
        let page = try swiftUIPage(layout: "vertical", text: ##""height": "fill_container", "width": "fill_container""##)
        #expect(page.contains(".frame(minHeight: 0, maxHeight: .infinity, alignment: .top)"), "\(page)")
        // Across the column the fill only leaves the text out of a fit parent: nothing is written.
        #expect(!page.contains("maxWidth: .infinity, alignment: .leading"), "\(page)")
    }

    @Test("SwiftUI: a fixed-width text's ignored fill height in a column fills its share below its width")
    func swiftUIFixedWidthColumnShare() throws {
        let page = try swiftUIPage(
            layout: "vertical", text: ##""width": 90, "height": "fill_container", "textGrowth": "fixed-width""##
        )
        #expect(page.contains(".frame(width: 90, alignment: .leading)"), "\(page)")
        #expect(page.contains(".frame(minHeight: 0, maxHeight: .infinity, alignment: .top)"), "\(page)")
    }

    @Test("SwiftUI: with no sibling filling the column, the text takes no share")
    func swiftUINoFillSibling() throws {
        let page = try swiftUIPage(layout: "vertical", text: ##""height": "fill_container""##, sibling: Self.fixedRect)
        #expect(!page.contains("maxHeight: .infinity"), "\(page)")
    }
}
