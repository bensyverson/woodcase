//
//  FigmaImportPagesTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Each visible Figma page is a Pen page of the import (``FigmaImport/pages``), named as
/// Figma names it, with its layers at their positions on it. The page Figma keeps
/// components and styles on (`internalOnly`) is not one.
struct FigmaImportPagesTests {
    private typealias Fixtures = FigmaImportFixtures

    /// Two visible pages, "Page 1" holding `Alpha` and "Second" holding `Beta` and `Gamma`,
    /// and an internal page holding `Hidden`.
    private static func twoPages() -> KiwiRecord {
        Fixtures.message([
            Fixtures.nodeChange("ROUNDED_RECTANGLE", name: "Alpha", id: 10, x: 5, y: 6),
            Fixtures.nodeChange("CANVAS", name: "Second", id: 20, parent: Fixtures.guid(0, 0), position: "\""),
            Fixtures.nodeChange("ROUNDED_RECTANGLE", name: "Beta", id: 21, x: 7, y: 8, parent: Fixtures.guid(1, 20)),
            Fixtures.nodeChange(
                "ROUNDED_RECTANGLE", name: "Gamma", id: 22, x: 30, y: 8, parent: Fixtures.guid(1, 20), position: "\""
            ),
            Fixtures.nodeChange(
                "CANVAS", name: "Internal Only Canvas", id: 30, parent: Fixtures.guid(0, 0), position: "#",
                extra: ["internalOnly": .bool(true)]
            ),
            Fixtures.nodeChange("ROUNDED_RECTANGLE", name: "Hidden", id: 31, parent: Fixtures.guid(1, 30)),
        ])
    }

    @Test("Each visible Figma page is a page of the import, named as Figma names it")
    func pagesAreKept() throws {
        let result = try FigmaImporter().clip(from: Self.twoPages())

        #expect(result.pages.map(\.name) == ["Page 1", "Second"])
        let names = result.pages.map { page in
            page.clip.document.allPageChildren.map(\.common.name)
        }
        #expect(names == [["Alpha"], ["Beta", "Gamma"]])
    }

    @Test("A page's layers keep their coordinates on it")
    func coordinates() throws {
        let result = try FigmaImporter().clip(from: Self.twoPages())

        let beta = try #require(result.pages[1].clip.document.allPageChildren.first)
        #expect(beta.common.x == .literal(7))
        #expect(beta.common.y == .literal(8))
    }

    @Test("The internal page is not an import page, and nothing of it is imported")
    func internalPage() throws {
        let result = try FigmaImporter().clip(from: Self.twoPages())

        let everything = result.pages.flatMap(\.clip.document.allPageChildren).map(\.common.name)
        #expect(!everything.contains("Hidden"))
    }

    @Test("The whole import as one clip still holds every page's layers, for a paste onto one page")
    func flatClip() throws {
        let result = try FigmaImporter().clip(from: Self.twoPages())

        #expect(result.clip.document.firstPageChildren.map(\.common.name) == ["Alpha", "Beta", "Gamma"])
        #expect(result.clip.contentIDs.count == 3)
    }

    @Test("A page's clip pastes onto the Pen page it is given")
    func pasteEachPage() throws {
        let result = try FigmaImporter().clip(from: Self.twoPages())
        let target = try PasteFixture.document("""
        {"version":"2.26","children":[
         {"type":"page","id":"pgOne","name":"One","children":[]},
         {"type":"page","id":"pgTwo","name":"Two","children":[]}]}
        """)

        for (page, penPage) in zip(result.pages, ["pgOne", "pgTwo"]) {
            try PasteFixture.apply(page.clip.plan(into: target, at: .inPlace, onPage: penPage), to: target)
        }

        let one = target.rootIDs(onPage: "pgOne").compactMap { target.nodes[$0]?.common.name }
        let two = target.rootIDs(onPage: "pgTwo").compactMap { target.nodes[$0]?.common.name }
        #expect(one == ["Alpha"])
        #expect(two == ["Beta", "Gamma"])
    }

    @Test("A single-page selection is one page")
    func singlePage() throws {
        let result = try FigmaImporter().clip(from: Fixtures.message([
            Fixtures.nodeChange("ROUNDED_RECTANGLE", name: "Solo", id: 40),
        ]))

        #expect(result.pages.map(\.name) == ["Page 1"])
    }

    private static func instance(_ name: String, id: UInt32, of symbol: UInt32, parent: KiwiValue) -> KiwiRecord {
        Fixtures.nodeChange("INSTANCE", name: name, id: id, parent: parent, extra: [
            "symbolData": .message(KiwiRecord(typeName: "SymbolData", fields: ["symbolID": Fixtures.guid(1, symbol)])),
        ])
    }

    /// Pastes each page clip in order into a fresh two-page document; returns it with its
    /// dangling refs and the names of its components.
    private static func pasted(_ result: FigmaImport) throws -> (dangling: [String], components: [String]) {
        let document = try PasteFixture.document("""
        {"version":"2.26","children":[
         {"type":"page","id":"pgOne","name":"A","children":[]},
         {"type":"page","id":"pgTwo","name":"B","children":[]}]}
        """)
        for (page, id) in zip(result.pages, ["pgOne", "pgTwo"]) {
            try PasteFixture.apply(page.clip.plan(into: document, at: .inPlace, onPage: id), to: document)
        }
        var dangling: [String] = []
        var components: [String] = []
        for node in document.nodes.values {
            if case let .ref(data) = node.kind, document.nodes[data.ref] == nil {
                dangling.append(node.id)
            }
            if node.isComponentDefinition {
                components.append(node.common.name ?? "")
            }
        }
        return (dangling, components.sorted())
    }

    @Test("Every page clip carries the unselected component it draws, and pasting all the pages in order holds it once")
    func definitionInEveryClip() throws {
        let result = try FigmaImporter().clip(from: Fixtures.message([
            Fixtures.nodeChange(
                "CANVAS", name: "Internal Only Canvas", id: 30, parent: Fixtures.guid(0, 0), position: "#",
                extra: ["internalOnly": .bool(true)]
            ),
            Fixtures.nodeChange("SYMBOL", name: "Chip", id: 70, parent: Fixtures.guid(1, 30)),
            Self.instance("OnOne", id: 71, of: 70, parent: Fixtures.guid(0, 1)),
            Fixtures.nodeChange("CANVAS", name: "Second", id: 20, parent: Fixtures.guid(0, 0), position: "\""),
            Self.instance("OnTwo", id: 72, of: 70, parent: Fixtures.guid(1, 20)),
        ]))

        let carried = result.pages.map { page in
            page.clip.document.allPageChildren.filter { !page.clip.contentIDs.contains($0.id) }.map(\.common.name)
        }
        #expect(carried == [["Chip"], ["Chip"]])
        let pasted = try Self.pasted(result)
        #expect(pasted.dangling.isEmpty)
        #expect(pasted.components == ["Chip"])
    }

    @Test("An instance on one page of a component selected on a later page pastes with no dangling ref")
    func componentSelectedOnAnotherPage() throws {
        let result = try FigmaImporter().clip(from: Fixtures.message([
            Self.instance("OnOne", id: 71, of: 70, parent: Fixtures.guid(0, 1)),
            Fixtures.nodeChange("CANVAS", name: "Second", id: 20, parent: Fixtures.guid(0, 0), position: "\""),
            Fixtures.nodeChange("SYMBOL", name: "Chip", id: 70, parent: Fixtures.guid(1, 20)),
            Self.instance("OnTwo", id: 72, of: 70, parent: Fixtures.guid(1, 20)),
        ]))

        let pasted = try Self.pasted(result)
        #expect(pasted.dangling.isEmpty)
        // The later page's own selected master is pasted as content, which a paste never
        // reuses, so it arrives beside the carried copy the earlier page's instance draws.
        #expect(pasted.components == ["Chip", "Chip 2"])
    }
}
