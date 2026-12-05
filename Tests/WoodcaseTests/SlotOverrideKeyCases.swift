//
//  SlotOverrideKeyCases.swift
//  WoodcaseTests
//

import Foundation
import Testing
@testable import Woodcase

/// The override-key fixtures, read as authored and as Pen 0.3.22 re-saved them.
///
/// Each holds one artboard per key form, named for it, whose first child is an instance
/// carrying one override or a few.
enum SlotOverrideKeyCases {
    /// One instance of a fixture: its artboard, its component, and its keys as authored
    /// and as Pen re-saved them.
    struct Case: CustomTestStringConvertible, Sendable {
        let fixture: String
        let artboard: String
        let instance: String
        let component: String
        let authored: [String]
        let saved: [String]

        var testDescription: String {
            artboard
        }

        /// The authored keys Pen's save no longer holds.
        var dropped: [String] {
            authored.filter { !saved.contains($0) }
        }
    }

    static let fixtures = [
        SlotOverrideKeysSnapshotTests.fixture, "slot-override-key-forms", "slot-override-replacements",
    ]

    static func url(_ file: String) -> URL {
        SlotOverrideKeysSnapshotTests.fixturesDir.appendingPathComponent(file)
    }

    /// A document, its pages (format 2.26, which Woodcase does not model yet) flattened
    /// into one list of top-level nodes.
    static func document(_ file: String) throws -> PenDocument {
        let data = try Data(contentsOf: url(file))
        var json = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
        let children = json["children"] as? [[String: Any]] ?? []
        guard children.first?["type"] as? String == "page" else { return try PenParser.parse(data) }
        json["children"] = children.flatMap { $0["children"] as? [[String: Any]] ?? [] }
        json["version"] = "2.21"
        return try PenParser.parse(JSONSerialization.data(withJSONObject: json))
    }

    private static func instances(in file: String) throws -> [String: (id: String, component: String, keys: [String])] {
        var result: [String: (id: String, component: String, keys: [String])] = [:]
        for artboard in try document(file).pages[0].children where artboard.common.reusable != true {
            guard let name = artboard.common.name,
                  let instance = artboard.kind.inlineChildren.first,
                  case let .ref(data) = instance.kind
            else { continue }
            result[name] = (instance.id, data.ref, (data.descendants ?? [:]).keys.sorted())
        }
        return result
    }

    static func cases(in fixture: String) throws -> [Case] {
        let authored = try instances(in: "\(fixture).pen")
        let saved = try instances(in: "\(fixture).pen-saved.pen")
        return try artboards(in: fixture).compactMap { name in
            guard let instance = authored[name] else { return nil }
            return Case(
                fixture: fixture, artboard: name, instance: instance.id, component: instance.component,
                authored: instance.keys, saved: saved[name]?.keys ?? []
            )
        }
    }

    static func all() throws -> [Case] {
        try fixtures.flatMap(cases(in:))
    }

    /// The names of a fixture's artboards, in document order.
    static func artboards(in fixture: String) throws -> [String] {
        try document("\(fixture).pen").pages[0].children
            .filter { $0.common.reusable != true }
            .compactMap(\.common.name)
    }

    static func registry(of fixture: String) throws -> [String: PenNode] {
        try PenRefExpander.buildRegistry(from: document("\(fixture).pen").pages[0].children)
    }
}
