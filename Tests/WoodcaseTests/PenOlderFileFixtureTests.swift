//
//  PenOlderFileFixtureTests.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// Committed 2.22 and 2.25 files migrate to 2.26 changing only what is listed, and a
/// malformed 2.26 file is repaired without losing a node.
struct PenOlderFileFixtureTests {
    private func fixture(_ name: String) throws -> Data {
        try Data(contentsOf: PenMigrationManifest.folder.appending(path: name))
    }

    private func object(_ value: AnyCodable?) -> [String: AnyCodable] {
        if case let .dictionary(object)? = value {
            object
        } else {
            [:]
        }
    }

    private func list(_ value: AnyCodable?) -> [AnyCodable] {
        if case let .array(array)? = value {
            array
        } else {
            []
        }
    }

    /// What migrating `name` changes: the root's nodes compared with the one page's, so
    /// that the wrap itself is not a difference.
    private func migration(_ name: String, page: String) throws -> [String] {
        let data = try fixture(name)
        let before = try object(JSONDifference.value(data))
        let after = try object(JSONDifference.value(PenParser.encodeForFile(PenParser.parse(data))))
        #expect(after["version"] == .string("2.26"))
        #expect(Set(after.keys) == ["version", "children"])
        let pages = list(after["children"]).map(object)
        #expect(pages.map { $0["id"] } == [.string(page)])
        #expect(pages.map { $0["name"] } == [.string("Page 1")])
        return JSONDifference.lines(
            from: before["children"] ?? .null, to: pages.first?["children"] ?? .null
        )
    }

    @Test("A 2.22 file gains a page, completed browser addresses and native note colors")
    func from222() throws {
        let changes = try migration("migrate-2.22.pen", page: "page2")
        #expect(changes == [
            "+ [0].children[1].color \"#A5D6A7\"",
            "- [0].children[1].metadata.woodcase.tint",
            "~ [0].children[2].url \"https://example.com/docs\"",
            "~ [0].children[3].url \"http://localhost:3000\"",
            "- [0].layoutIncludeStroke",
        ])
    }

    @Test("A 2.25 file keeps its bare browser address and its variants")
    func from225() throws {
        let changes = try migration("migrate-2.25.pen", page: "page3")
        #expect(changes == [
            "+ [0].children[1].color \"#F8BBD0\"",
            "- [0].children[1].metadata",
            "- [0].layoutIncludeStroke",
        ])
    }

    /// Every node of a file, as its type and width, which no repair changes.
    private func nodes(_ values: [AnyCodable]) -> [String] {
        values.flatMap { value -> [String] in
            let node = object(value)
            let own = node["type"] == .string("page")
                ? [] : ["\(PenPostIt.json(node["type"] ?? .null)) \(PenPostIt.json(node["width"] ?? .null))"]
            return own + nodes(list(node["children"]))
        }
    }

    @Test("A malformed 2.26 file keeps every node, page and page key")
    func malformed() throws {
        let data = try fixture("pages-malformed.pen")
        let before = try object(JSONDifference.value(data))
        let after = try object(JSONDifference.value(PenParser.encodeCanonical(PenParser.parse(data))))
        #expect(nodes(list(after["children"])).sorted() == nodes(list(before["children"])).sorted())
        let pages = list(after["children"]).map(object)
        #expect(pages.map { $0["name"] } == [.string("One"), .string("Two"), .string("Nested")])
        #expect(pages.first?["metadata"] == .dictionary(["type": .string("note"), "k": .int(1)]))
    }
}
