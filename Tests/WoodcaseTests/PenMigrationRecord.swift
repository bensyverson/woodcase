//
//  PenMigrationRecord.swift
//  WoodcaseTests
//

import Foundation
@testable import Woodcase

/// What a saved document says about its shape: each page's nodes by id and type, and the
/// properties a migration rewrites. `scripts/pen-migration-manifest` reads Pen's re-save
/// the same way: change both together.
struct PenMigrationRecord {
    /// One node, or one `ref` override, of a page.
    struct Entry: Friendly {
        /// Where it sits: the ids above it, then `<id> <type>`, or `@<key>` for an
        /// override.
        var path: String

        /// The migrated properties it writes, as JSON values.
        var properties: [String: AnyCodable]
    }

    /// One page.
    struct Page: Friendly {
        var id: String?
        var name: String?
        var entries: [Entry]
    }

    var pages: [Page]

    private static let separator = " > "
    private static let plainKeys = [
        "url", "layoutIncludeStroke", "model", "library", "icon", "iconFontName", "iconFontFamily",
    ]
    private static let groupKeys = ["layout", "gap", "padding", "justifyContent", "alignItems", "width", "height"]

    /// Reads the record of Woodcase's own save of a document.
    init(saving document: PenDocument) throws {
        let data = try JSONEncoder().encode(document)
        let tree = try JSONDecoder().decode([String: AnyCodable].self, from: data)
        pages = Self.list(tree["children"]).map { page in
            let object = Self.object(page) ?? [:]
            var entries: [Entry] = []
            Self.record(Self.list(object["children"]), under: [], into: &entries)
            return Page(id: Self.string(object["id"]), name: Self.string(object["name"]), entries: entries)
        }
    }

    /// Reads one page of the manifest, whose nodes are lines indented by their depth.
    static func page(id: String?, name: String?, lines: [String]) throws -> Page {
        var above: [String] = []
        let entries = try lines.map { line -> Entry in
            let text = line.drop { $0 == " " }
            let depth = (line.count - text.count) / 2
            var head = String(text)
            var properties: [String: AnyCodable] = [:]
            if let start = text.range(of: " {\"") {
                head = String(text[..<start.lowerBound])
                let json = text[text.index(after: start.lowerBound)...]
                properties = try JSONDecoder().decode([String: AnyCodable].self, from: Data(json.utf8))
            }
            above = Array(above.prefix(depth))
            above.append(head)
            return Entry(path: above.joined(separator: separator), properties: properties)
        }
        return Page(id: id, name: name, entries: entries)
    }

    private static func record(_ nodes: [AnyCodable], under above: [String], into entries: inout [Entry]) {
        for value in nodes {
            guard let node = object(value) else { continue }
            let path = above + ["\(string(node["id"]) ?? "None") \(string(node["type"]) ?? "None")"]
            entries.append(Entry(path: path.joined(separator: separator), properties: migrated(node)))
            record(list(node["children"]), under: path, into: &entries)
            let descendants = object(node["descendants"]) ?? [:]
            for key in descendants.keys.sorted() {
                guard let override = object(descendants[key]) else { continue }
                let here = path + ["@\(key)"]
                if override["type"] != nil {
                    entries.append(Entry(path: here.joined(separator: separator), properties: [:]))
                    record([.dictionary(override)], under: here, into: &entries)
                } else {
                    let properties = migrated(override)
                    guard !properties.isEmpty || override["children"] != nil else { continue }
                    entries.append(Entry(path: here.joined(separator: separator), properties: properties))
                    record(list(override["children"]), under: here, into: &entries)
                }
            }
        }
    }

    private static func migrated(_ node: [String: AnyCodable]) -> [String: AnyCodable] {
        let type = string(node["type"])
        var keys = plainKeys
        if type == nil || ["note", "prompt", "context"].contains(type) {
            keys += ["color", "content"]
        }
        if type == "group" {
            keys += groupKeys
        }
        var result = node.filter { keys.contains($0.key) }
        let modes = ["fill", "stroke"].flatMap { imageModes(node[$0]) }
        if !modes.isEmpty {
            result["imageModes"] = .array(modes)
        }
        if let tint = object(object(node["metadata"])?["woodcase"])?["tint"] {
            result["tint"] = tint
        }
        return result
    }

    private static func imageModes(_ value: AnyCodable?) -> [AnyCodable] {
        guard let value else { return [] }
        let items: [AnyCodable] = if case let .array(array) = value {
            array
        } else {
            [value]
        }
        return items.flatMap { item -> [AnyCodable] in
            guard let paint = object(item) else { return [] }
            if string(paint["type"]) == "image" {
                return [paint["mode"] ?? .string("cover")]
            }
            return imageModes(paint["fill"])
        }
    }

    private static func object(_ value: AnyCodable?) -> [String: AnyCodable]? {
        if case let .dictionary(object)? = value {
            object
        } else {
            nil
        }
    }

    private static func list(_ value: AnyCodable?) -> [AnyCodable] {
        if case let .array(array)? = value {
            array
        } else {
            []
        }
    }

    private static func string(_ value: AnyCodable?) -> String? {
        if case let .string(text)? = value {
            text
        } else {
            nil
        }
    }
}
